import {createClient} from "npm:@supabase/supabase-js@2";
import {jwtVerify,createRemoteJWKSet} from "npm:jose@5.9.6";
import webpush from "npm:web-push@3.6.7";
const SUPABASE_URL=Deno.env.get("SUPABASE_URL")!,PUB=JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS")||"{}").default,SECRET=JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS")||"{}").default;
const VAPID_PUBLIC_KEY=Deno.env.get("VAPID_PUBLIC_KEY")||"",VAPID_PRIVATE_KEY=Deno.env.get("VAPID_PRIVATE_KEY")||"",VAPID_SUBJECT=Deno.env.get("VAPID_SUBJECT")||"https://log-ignore.github.io/study_motivate_app/";
const db=createClient(SUPABASE_URL,SECRET,{auth:{persistSession:false,autoRefreshToken:false}});
const JWKS=createRemoteJWKSet(new URL(SUPABASE_URL+"/auth/v1/.well-known/jwks.json")),ISSUER=SUPABASE_URL+"/auth/v1";
const cors={"Access-Control-Allow-Origin":"https://log-ignore.github.io","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Vary":"Origin"};
const out=(x:unknown,s=200)=>new Response(JSON.stringify(x),{status:s,headers:{...cors,"Content-Type":"application/json","Cache-Control":"no-store"}}),bad=(m:string,s=400)=>out({error:m},s);
function validEndpoint(value:unknown){if(typeof value!=="string"||value.length>2048)return false;try{const u=new URL(value);return u.protocol==="https:"&&(!u.port||u.port==="443")&&(u.hostname==="fcm.googleapis.com"||u.hostname==="updates.push.services.mozilla.com"||u.hostname==="web.push.apple.com"||u.hostname.endsWith(".notify.windows.com"))}catch{return false}}
async function verifyUser(req:Request){const h=req.headers.get("authorization")||"",m=h.match(/^Bearer\s+(.+)$/i);if(!m)throw new Response("ログインしてください。",{status:401});let p:any;try{({payload:p}=await jwtVerify(m[1],JWKS,{issuer:ISSUER,audience:"authenticated"}))}catch{throw new Response("認証トークンが無効です。",{status:401})}if(typeof p.sub!=="string")throw new Response("認証情報が不正です。",{status:401});const {data:u,error}=await db.from("app_users").select("id,is_admin,is_disabled").eq("id",p.sub).maybeSingle();if(error)throw error;if(!u||u.is_disabled)throw new Response("アカウントが無効です。",{status:403});return u}
async function verifyAdmin(req:Request,token:unknown){const u=await verifyUser(req);if(!u.is_admin)throw new Response("管理者権限がありません。",{status:403});if(typeof token!=="string"||!token)throw new Response("管理者パスワードの再確認が必要です。",{status:401});let p:any;try{({payload:p}=await jwtVerify(token,JWKS,{issuer:ISSUER,audience:"admin-step-up"}))}catch{throw new Response("管理者パスワードの確認期限が切れました。",{status:401})}if(p.purpose!=="admin_step_up"||p.sub!==u.id)throw new Response("管理者パスワード確認トークンが不正です。",{status:403});return u}
Deno.serve(async req=>{if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});if(req.method!=="POST")return bad("Method not allowed",405);if(req.headers.get("apikey")!==PUB)return bad("Unauthorized",401);let b:any;try{const reader=req.body?.getReader();if(!reader)return bad("リクエスト本文がありません。");const chunks:Uint8Array[]=[];let size=0;while(true){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>16384){await reader.cancel();return bad("リクエストが大きすぎます。",413);}chunks.push(value);}const raw=new Uint8Array(size);let offset=0;for(const chunk of chunks){raw.set(chunk,offset);offset+=chunk.length;}b=JSON.parse(new TextDecoder().decode(raw));}catch{return bad("リクエスト形式が不正です。")}
try{
if(b.action==="config"){if(!VAPID_PUBLIC_KEY)return bad("プッシュ通知の公開鍵が未設定です。",503);return out({public_key:VAPID_PUBLIC_KEY})}
if(b.action==="subscribe"){const u=await verifyUser(req),sub=b.subscription;if(!sub||!validEndpoint(sub.endpoint)||typeof sub.keys?.p256dh!=="string"||sub.keys.p256dh.length>200||typeof sub.keys?.auth!=="string"||sub.keys.auth.length>100)return bad("購読情報が不正です。");const {data:claimed,error}=await db.rpc("claim_push_subscription",{p_user_id:u.id,p_endpoint:sub.endpoint,p_subscription:sub});if(error)throw error;if(claimed!==true)return bad("この通知先は別のアカウントに登録されています。",409);return out({ok:true})}
if(b.action==="unsubscribe"){const u=await verifyUser(req),endpoint=String(b.endpoint||"");if(!endpoint.startsWith("https://"))return bad("購読先が不正です。");const {error}=await db.from("push_subscriptions").delete().eq("user_id",u.id).eq("endpoint",endpoint);if(error)throw error;return out({ok:true})}if(b.action==="group_message_event")return out({ok:true,notificationsDisabled:true,sent:0,notices:0});
if(b.action==="group_message_event"){
const actor=await verifyUser(req),groupId=String(b.group_id||""),messageId=String(b.message_id||"");
if(!/^[0-9a-f-]{36}$/i.test(groupId)||!/^[0-9a-f-]{36}$/i.test(messageId))return bad("グループまたはメッセージIDが不正です。");
const {data:message,error:messageError}=await db.from("group_messages").select("id,group_id,sender_id").eq("id",messageId).maybeSingle();
if(messageError)throw messageError;
if(!message||message.group_id!==groupId)return bad("メッセージが見つかりません。",404);
if(message.sender_id!==actor.id)return bad("送信者本人のみ通知を実行できます。",403);
const {data:membership,error:membershipError}=await db.from("group_members").select("user_id").eq("group_id",groupId).eq("user_id",actor.id).maybeSingle();
if(membershipError)throw membershipError;
if(!membership)return bad("グループメンバーではありません。",403);
const [groupResult,membersResult,senderResult]=await Promise.all([
db.from("study_groups").select("name").eq("id",groupId).maybeSingle(),
db.from("group_members").select("user_id").eq("group_id",groupId),
db.from("profiles").select("display_name,username").eq("id",actor.id).maybeSingle()
]);
if(groupResult.error)throw groupResult.error;
if(membersResult.error)throw membersResult.error;
if(senderResult.error)throw senderResult.error;
const recipients=[...new Set((membersResult.data||[]).map(x=>x.user_id).filter(id=>id!==actor.id))];
if(!recipients.length)return out({ok:true,sent:0,failed:0,notices:0});
const groupName=String(groupResult.data?.name||"グループ");
const senderName=String(senderResult.data?.display_name||senderResult.data?.username||"メンバー");
const noticeTitle="グループチャットに返信があります";
const noticeBody=groupName+"で"+senderName+"さんから新しいメッセージが届きました。";
// お知らせは全グループメンバー（送信者を除く）へ個別登録。source_keyで再試行・同時実行時の重複を防ぐ。
const noticeRows=recipients.map(userId=>({
user_id:userId,title:noticeTitle,body:noticeBody,notice_type:"system",
source_key:"group-message:"+messageId+":"+userId
}));
for(const notice of noticeRows){
const {error:noticeError}=await db.from("app_notices").insert(notice);
if(noticeError?.code==="23505")continue;
if(noticeError)throw noticeError;
}
// Pushの重複送信防止。お知らせ登録はPush購読の有無・VAPID設定に依存させない。
const {data:claimed,error:claimError}=await db.rpc("claim_group_message_push_event",{p_message_id:messageId});
if(claimError)throw claimError;
if(claimed!==true)return out({ok:true,duplicate:true,sent:0,failed:0,notices:recipients.length});
const {data:rows,error:subscriptionError}=await db.from("push_subscriptions").select("endpoint,subscription").in("user_id",recipients);
if(subscriptionError)throw subscriptionError;
if(!rows?.length){const {error:doneError}=await db.rpc("complete_group_message_push_event",{p_message_id:messageId,p_success:true,p_error:null});if(doneError)throw doneError;return out({ok:true,sent:0,failed:0,notices:recipients.length});}
if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY){await db.rpc("complete_group_message_push_event",{p_message_id:messageId,p_success:false,p_error:"VAPID鍵が未設定です。"});return bad("VAPID鍵が未設定です。",503);}
webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);
const payload=JSON.stringify({title:noticeTitle,body:noticeBody,url:"./",tag:"study-motivate-group-"+groupId+"-"+messageId});
let sent=0,failed=0,expired:string[]=[];
for(let i=0;i<rows.length;i+=25){
await Promise.all(rows.slice(i,i+25).map(async row=>{
try{await webpush.sendNotification(row.subscription,payload);sent++}
catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}
}));
}
if(expired.length){
const {error:cleanupError}=await db.from("push_subscriptions").delete().in("endpoint",expired);
if(cleanupError)console.error("expired group push subscription cleanup",cleanupError);
}
const {error:completeError}=await db.rpc("complete_group_message_push_event",{p_message_id:messageId,p_success:failed===0,p_error:failed?failed+"件のPush送信に失敗しました。":null});
if(completeError)throw completeError;
return out({ok:true,sent,failed,removed:expired.length,notices:recipients.length},failed?503:200);
}
if(b.action==="test_send"){const actor=await verifyAdmin(req,b.admin_password_token);const title=String(b.title||"").trim(),body=String(b.body||"").trim();if(!title||title.length>60||!body||body.length>300)return bad("通知内容を確認してください。");if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);const {data:rows,error}=await db.from("push_subscriptions").select("endpoint,subscription").eq("user_id",actor.id);if(error)throw error;let sent=0,failed=0,expired:string[]=[];for(const row of rows||[]){try{await webpush.sendNotification(row.subscription,JSON.stringify({title,body,url:"./",tag:"study-motivate-test-"+crypto.randomUUID()}));sent++}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}if(expired.length)await db.from("push_subscriptions").delete().in("endpoint",expired);const {data:notice,error:noticeError}=await db.from("app_notices").insert({user_id:actor.id,title,body,notice_type:"announcement"}).select("id").single();if(noticeError)throw noticeError;return out({ok:true,sent,failed,subscribers:(rows||[]).length,notice_id:notice.id})}
if(b.action==="broadcast"){await verifyAdmin(req,b.admin_password_token);if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);const title=String(b.title||"").trim(),body=String(b.body||"").trim(),url=String(b.url||"./");if(!title||title.length>60||!body||body.length>300||!(url==="./"||url==="/"))return bad("通知内容を確認してください。");webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);const {data:rows,error}=await db.from("push_subscriptions").select("user_id,endpoint,subscription");if(error)throw error;let sent=0,failed=0,expired:string[]=[];for(let i=0;i<(rows||[]).length;i+=25){const batch=rows!.slice(i,i+25);const results=await Promise.all(batch.map(async row=>{try{await webpush.sendNotification(row.subscription,JSON.stringify({title,body,url,tag:"study-motivate-update-"+crypto.randomUUID()}));sent++}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}));}if(expired.length){const {error:de}=await db.from("push_subscriptions").delete().in("endpoint",expired);if(de)console.error("expired subscription cleanup",de)}const {data:notice,error:noticeError}=await db.from("app_notices").insert({user_id:null,title,body,notice_type:"announcement"}).select("id").single();if(noticeError)throw noticeError;return out({ok:true,sent,failed,subscribers:rows.length,recipient_users:new Set((rows||[]).map((row:any)=>row.user_id).filter(Boolean)).size,removed:expired.length,notice_id:notice.id})}
if(b.action==="scheduled_create"){const actor=await verifyAdmin(req,b.admin_password_token);const title=String(b.title||"").trim(),body=String(b.body||"").trim(),url=String(b.url||"./"),when=new Date(b.scheduled_at);if(!title||title.length>60||!body||body.length>300||!Number.isFinite(when.getTime())||when.getTime()<Date.now()+60000||when.getTime()>Date.now()+365*86400000||!(url==="./"||url==="/"))return bad("通知内容または送信日時を確認してください。");const {data:row,error}=await db.from("scheduled_push_notifications").insert({created_by:actor.id,title,body,url,scheduled_at:when.toISOString()}).select("id,title,body,scheduled_at,status").single();if(error)throw error;return out({ok:true,...row})}
if(b.action==="scheduled_list"){await verifyAdmin(req,b.admin_password_token);const {data:rows,error}=await db.from("scheduled_push_notifications").select("id,title,body,url,scheduled_at,status,attempts,last_error,created_at").order("scheduled_at",{ascending:false}).limit(100);if(error)throw error;return out({notifications:rows||[]})}
if(b.action==="scheduled_cancel"){await verifyAdmin(req,b.admin_password_token);const id=String(b.id||"");if(!/^[0-9a-f-]{36}$/i.test(id))return bad("予約IDが不正です。");const {data:rows,error}=await db.from("scheduled_push_notifications").update({status:"cancelled",updated_at:new Date().toISOString()}).eq("id",id).eq("status","scheduled").select("id");if(error)throw error;if(!rows?.length)return bad("予約が見つからないか、すでに送信処理が始まっています。",409);return out({ok:true})}
if(b.action==="dispatch_scheduled"){const expected=Deno.env.get("PUSH_CRON_SECRET")||"",given=req.headers.get("x-cron-secret")||"";if(!expected||given!==expected)return bad("予約通知実行の認証に失敗しました。",401);if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);const {data:due,error}=await db.rpc("claim_due_scheduled_push_notifications");if(error)throw error;let processed=0,sent=0,failed=0,expired:string[]=[];for(const item of due||[]){processed++;let ok=true,errors:string[]=[];const {data:rows,error:se}=await db.from("push_subscriptions").select("endpoint,subscription");if(se){ok=false;errors.push(se.message)}else{for(let i=0;i<(rows||[]).length;i+=25){const batch=rows!.slice(i,i+25);await Promise.all(batch.map(async row=>{try{await webpush.sendNotification(row.subscription,JSON.stringify({title:item.title,body:item.body,url:item.url||"./",tag:"study-motivate-scheduled-"+item.id}));sent++}catch(e:any){failed++;ok=false;errors.push(String(e?.message||"Push送信失敗").slice(0,120));if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}))}}if(expired.length){await db.from("push_subscriptions").delete().in("endpoint",expired);expired=[]}const {error:ce}=await db.rpc("complete_scheduled_push_notification",{p_id:item.id,p_success:ok,p_error:errors.slice(0,3).join("; ")});if(ce)console.error("scheduled notification completion",item.id,ce);const {error:ne}=await db.from("app_notices").insert({user_id:null,title:item.title,body:item.body,notice_type:"announcement"});if(ne)console.error("scheduled push notice save failed",item.id,ne)}return out({ok:true,processed,sent,failed})}
if(b.action==="test_reminder_schedule"){
const actor=await verifyUser(req),testId=String(b.test_id||""),enabled=b.enabled!==false;
if(!testId||testId.length>80)return bad("テストIDが不正です。");
if(!enabled){const {error}=await db.from("test_push_reminders").delete().eq("user_id",actor.id).eq("test_id",testId);if(error)throw error;return out({ok:true,enabled:false})}
const testName=String(b.test_name||"").trim(),testDate=String(b.test_date||"");
const parsedDate=new Date(testDate+"T00:00:00Z"),validDate=/^\d{4}-\d{2}-\d{2}$/.test(testDate)&&!Number.isNaN(parsedDate.getTime())&&parsedDate.toISOString().slice(0,10)===testDate;
const todayJst=new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Tokyo",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date());
if(!testName||testName.length>100||!validDate||testDate<todayJst)return bad("テスト名または実施日を確認してください。");
const {error}=await db.from("test_push_reminders").upsert({user_id:actor.id,test_id:testId,test_name:testName,test_date:testDate,updated_at:new Date().toISOString()},{onConflict:"user_id,test_id"});
if(error)throw error;
return out({ok:true,enabled:true});
}
if(b.action==="dispatch_test_reminders"){
const expected=Deno.env.get("PUSH_CRON_SECRET")||"",given=req.headers.get("x-cron-secret")||"";
if(!expected||given!==expected)return bad("テスト通知の実行認証に失敗しました。",401);
if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);
const todayJst=new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Tokyo",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date());
const {error:cleanupError}=await db.from("test_push_reminders").delete().lt("test_date",todayJst);
if(cleanupError)throw cleanupError;
const {data:plans,error}=await db.from("test_push_reminders").select("user_id,test_id,test_name,test_date").gte("test_date",todayJst);
if(error)throw error;
webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);
let sent=0,failed=0,skipped=0,expired:string[]=[];
for(const plan of plans||[]){
const {data:subs,error:subError}=await db.from("push_subscriptions").select("endpoint,subscription").eq("user_id",plan.user_id);
if(subError)throw subError;
if(!subs?.length){skipped++;continue}
const days=Math.max(0,Math.round((Date.parse(plan.test_date+"T00:00:00Z")-Date.parse(todayJst+"T00:00:00Z"))/86400000));
const title=days===0?"テスト当日":"テストまであと"+days+"日";
const body=days===0?plan.test_name+"のテスト当日です。落ち着いて取り組みましょう。":plan.test_name+"まであと"+days+"日です。今日の学習を進めましょう。";
const {error:claimError}=await db.from("test_push_reminder_events").insert({user_id:plan.user_id,test_id:plan.test_id,reminder_date:todayJst});
if(claimError?.code==="23505"){skipped++;continue}
if(claimError)throw claimError;
let planFailed=false;
for(const row of subs){try{await webpush.sendNotification(row.subscription,JSON.stringify({title,body,url:"./",tag:"study-motivate-test-"+plan.test_id+"-"+todayJst}));sent++}catch(e:any){failed++;planFailed=true;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}
if(planFailed){const {error:releaseError}=await db.from("test_push_reminder_events").delete().eq("user_id",plan.user_id).eq("test_id",plan.test_id).eq("reminder_date",todayJst);if(releaseError)console.error("test reminder retry marker cleanup",releaseError)}
}
if(expired.length){const {error}=await db.from("push_subscriptions").delete().in("endpoint",expired);if(error)console.error("expired test reminder cleanup",error)}
return out({ok:true,scheduled:(plans||[]).length,sent,failed,skipped,removed:expired.length},failed?503:200);
}
if(b.action==="group_action_event"){
const actor=await verifyUser(req),requestId=String(b.request_id||""),stage=String(b.stage||"");
if(!/^[0-9a-f-]{36}$/i.test(requestId)||!["created","response"].includes(stage))return bad("グループ通知の指定が不正です。");
const {data:request,error:requestError}=await db.from("group_action_requests").select("id,group_id,action_type,requester_id,recipient_id,status").eq("id",requestId).maybeSingle();
if(requestError)throw requestError;
if(!request)return bad("グループ申請が見つかりません。",404);
let targetId:string;
if(stage==="created"){
 if(request.requester_id!==actor.id||request.status!=="pending")return bad("通知を送信する権限がありません。",403);
 targetId=request.recipient_id;
}else{
 if(request.recipient_id!==actor.id||request.status==="pending")return bad("通知を送信する権限がありません。",403);
 targetId=request.requester_id;
}
const [{data:group,error:groupError},{data:profile,error:profileError},{data:subscriptions,error:subscriptionError}]=await Promise.all([
 db.from("study_groups").select("name").eq("id",request.group_id).maybeSingle(),
 db.from("profiles").select("display_name,username").eq("id",actor.id).maybeSingle(),
 db.from("push_subscriptions").select("endpoint,subscription").eq("user_id",targetId)
]);
if(groupError)throw groupError;if(profileError)throw profileError;if(subscriptionError)throw subscriptionError;
if(!subscriptions?.length)return out({ok:true,sent:0});
if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);
const {error:claimError}=await db.from("group_action_push_events").insert({request_id:requestId,stage});
if(claimError){if(claimError.code==="23505")return out({ok:true,duplicate:true,sent:0});throw claimError;}
const groupName=String(group?.name||"グループ"),actorName=String(profile?.display_name||profile?.username||"メンバー");
let title="",body="";
if(stage==="created"&&request.action_type==="invite"){title="グループへの招待";body=actorName+"さんから「"+groupName+"」に招待されました。"}
else if(stage==="created"&&request.action_type==="exit"){title="グループ退出の承認依頼";body=actorName+"さんから「"+groupName+"」の退出申請が届きました。"}
else if(stage==="response"&&request.action_type==="invite"){title="グループ招待の回答";body=actorName+"さんが「"+groupName+"」への招待を"+(request.status==="accepted"?"承認しました。":"辞退しました。")}
else{title="グループ退出申請の回答";body=actorName+"さんが「"+groupName+"」からの退出申請を"+(request.status==="accepted"?"承認しました。":"却下しました。")}
webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);
let sent=0,failed=0,expired:string[]=[];
for(const row of subscriptions){try{await webpush.sendNotification(row.subscription,JSON.stringify({title,body,url:"./",tag:"study-motivate-group-action-"+requestId+"-"+stage}));sent++}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}
if(expired.length)await db.from("push_subscriptions").delete().in("endpoint",expired);
if(failed>0){const {error:releaseError}=await db.from("group_action_push_events").delete().eq("request_id",requestId).eq("stage",stage);if(releaseError)console.error("group action retry marker cleanup",releaseError)}
return out({ok:true,sent,failed},failed?503:200);
}
if(b.action==="timer_event"){const u=await verifyUser(req),event=String(b.event||"");const messages:any={five_minutes:{title:"学習タイマー",body:"設定時間の残り5分です。"},one_minute:{title:"学習タイマー",body:"設定時間の残り1分です。"},complete:{title:"学習タイマー終了",body:"設定した学習時間が終了しました。"},streak_risk:{title:"連続記録を守りましょう",body:"今日はまだ30分の学習に達していません。少しだけでも学習を進めてみましょう。"}};const milestone=event.match(/^milestone_(\d{2,4})$/);if(milestone&&Number(milestone[1])>=30&&Number(milestone[1])<=1440&&Number(milestone[1])%30===0)messages[event]={title:"学習の節目を達成",body:milestone[1]+"分の学習を達成しました。この調子で続けましょう。"};if(!messages[event])return bad("通知イベントが不正です。");if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);const {data:rows,error}=await db.from("push_subscriptions").select("endpoint,subscription").eq("user_id",u.id);if(error)throw error;webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);let sent=0,failed=0,expired:string[]=[];for(const row of rows||[]){try{await webpush.sendNotification(row.subscription,JSON.stringify({...messages[event],url:"./",tag:"study-motivate-timer-"+event+"-"+crypto.randomUUID()}));sent++}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}if(expired.length)await db.from("push_subscriptions").delete().in("endpoint",expired);return out({ok:true,sent,failed,...messages[event]})}
if(b.action==="friend_study_event"){
const actor=await verifyUser(req),secondsToday=Number(b.seconds_today);
if(!Number.isInteger(secondsToday)||secondsToday<1800||secondsToday>86400)return bad("学習時間が通知条件を満たしていません。");
const {data:recipients,error:recipientError}=await db.rpc("get_friend_study_notification_recipients",{p_sender_id:actor.id});
if(recipientError)throw recipientError;
const targets=Array.isArray(recipients)?recipients:[];
if(!targets.length)return out({ok:true,sent:0,recipients:0});
const parts=new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Tokyo",year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(new Date()),dateParts=Object.fromEntries(parts.map(x=>[x.type,x.value])),eventDate=dateParts.year+"-"+dateParts.month+"-"+dateParts.day;
const ids=[...new Set(targets.map((x:any)=>x.user_id).filter(Boolean))];
const {data:profile,error:profileError}=await db.from("profiles").select("display_name,username,share_stats").eq("id",actor.id).maybeSingle();
if(profileError)throw profileError;
if(!profile?.share_stats)return out({ok:true,sent:0,recipients:0});
const {data:rows,error:subscriptionError}=await db.from("push_subscriptions").select("user_id,endpoint,subscription").in("user_id",ids);
if(subscriptionError)throw subscriptionError;
if(!rows?.length)return out({ok:true,sent:0,recipients:ids.length});
if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);
const {data:claimed,error:claimError}=await db.rpc("claim_friend_study_notification",{p_sender_id:actor.id,p_event_date:eventDate});
if(claimError)throw claimError;
if(claimed!==true)return out({ok:true,duplicate:true,sent:0,recipients:targets.length});
webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);
const senderName=String(profile.display_name||profile.username||"フレンド");
const payload=JSON.stringify({title:"フレンドが学習中",body:senderName+"さんが今日の学習を30分以上行いました。",url:"./",tag:"study-motivate-friend-study-"+actor.id+"-"+eventDate});
let sent=0,failed=0,expired:string[]=[];
for(let i=0;i<rows.length;i+=25){await Promise.all(rows.slice(i,i+25).map(async row=>{try{await webpush.sendNotification(row.subscription,payload);sent++}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}))}
if(expired.length){const {error:cleanupError}=await db.from("push_subscriptions").delete().in("endpoint",expired);if(cleanupError)console.error("expired friend study subscription cleanup",cleanupError)}
return out({ok:true,sent,failed,recipients:ids.length,removed:expired.length},failed?503:200);
}
if(b.action==="dispatch_streak_risk"){
const expected=Deno.env.get("PUSH_CRON_SECRET")||"",given=req.headers.get("x-cron-secret")||"";
if(!expected||given!==expected)return bad("連続記録通知の実行認証に失敗しました。",401);
if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);
const parts=new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Tokyo",year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(new Date()),dp=Object.fromEntries(parts.map(x=>[x.type,x.value])),today=dp.year+"-"+dp.month+"-"+dp.day;
const prevDate=new Date(Date.UTC(Number(dp.year),Number(dp.month)-1,Number(dp.day)-1)).toISOString().slice(0,10);
const [yesterdayResult,todayResult]=await Promise.all([
db.from("study_daily_stats").select("user_id").eq("study_date",prevDate).gte("total_seconds",1800),
db.from("study_daily_stats").select("user_id").eq("study_date",today).gte("total_seconds",1800)
]);
if(yesterdayResult.error)throw yesterdayResult.error;
if(todayResult.error)throw todayResult.error;
const todayIds=new Set((todayResult.data||[]).map((x:any)=>x.user_id));
const candidates=[...new Set((yesterdayResult.data||[]).map((x:any)=>x.user_id).filter((id:any)=>id&&!todayIds.has(id)))];
if(!candidates.length)return out({ok:true,candidates:0,sent:0});
const [profilesResult,usersResult]=await Promise.all([
db.from("profiles").select("id,display_name,username,notify_streak_risk").in("id",candidates).eq("notify_streak_risk",true),
db.from("app_users").select("id").in("id",candidates).eq("is_disabled",false)
]);
if(profilesResult.error)throw profilesResult.error;
if(usersResult.error)throw usersResult.error;
const enabled=new Set((usersResult.data||[]).map((x:any)=>x.id));
const profiles=(profilesResult.data||[]).filter((x:any)=>enabled.has(x.id));
const ids=profiles.map((x:any)=>x.id);
if(!ids.length)return out({ok:true,candidates:candidates.length,sent:0});
const {data:subscriptions,error:subscriptionError}=await db.from("push_subscriptions").select("user_id,endpoint,subscription").in("user_id",ids);
if(subscriptionError)throw subscriptionError;
if(!subscriptions?.length)return out({ok:true,candidates:candidates.length,sent:0});
webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);
const byUser=new Map(profiles.map((x:any)=>[x.id,x]));
let sent=0,failed=0,skipped=0,expired:string[]=[];
for(const profile of profiles){
const {data:claimed,error:claimError}=await db.rpc("claim_motivation_notification",{p_user_id:profile.id,p_event_date:today,p_event_type:"streak_risk"});
if(claimError)throw claimError;
if(claimed!==true){skipped++;continue}
const userRows=subscriptions.filter((row:any)=>row.user_id===profile.id);
for(const row of userRows){
try{
await webpush.sendNotification(row.subscription,JSON.stringify({title:"連続記録を守りましょう",body:"昨日までの学習を今日もつなげましょう。今日はまだ30分に達していません。",url:"./",tag:"study-motivate-streak-risk-"+profile.id+"-"+today}));
sent++;
}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}
}
}
if(expired.length){const {error:cleanupError}=await db.from("push_subscriptions").delete().in("endpoint",expired);if(cleanupError)console.error("expired streak push subscription cleanup",cleanupError)}
return out({ok:true,candidates:candidates.length,sent,failed,skipped,removed:expired.length},failed?503:200);
}
if(b.action==="automation_broadcast"){const expected=Deno.env.get("PUSH_AUTOMATION_SECRET")||"",given=req.headers.get("x-automation-secret")||"";if(!expected||given!==expected)return bad("自動通知の認証に失敗しました。",401);const title=String(b.title||"").trim(),body=String(b.body||"").trim();if(!title||title.length>60||!body||body.length>300)return bad("通知内容を確認してください。");if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);const {data:rows,error}=await db.from("push_subscriptions").select("endpoint,subscription");if(error)throw error;let sent=0,failed=0,expired:string[]=[];for(const row of rows||[]){try{await webpush.sendNotification(row.subscription,JSON.stringify({title,body,url:"./",tag:"study-motivate-lifecycle-"+crypto.randomUUID()}));sent++}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}if(expired.length)await db.from("push_subscriptions").delete().in("endpoint",expired);const {error:noticeError}=await db.from("app_notices").insert({user_id:null,title,body,notice_type:"announcement"});if(noticeError)throw noticeError;return out({ok:true,sent,failed,removed:expired.length})}
return bad("Unknown action",400)
}catch(e){if(e instanceof Response)return out({error:await e.text()},e.status);console.error("push-notifications",e);return bad("プッシュ通知処理に失敗しました。Edge Functionログを確認してください。",500)}
});
