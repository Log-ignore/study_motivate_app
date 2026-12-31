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

async function sendWebPush(subscription:any,payload:string){
 const endpoint=String(subscription?.endpoint||"");
 try{
  const host=new URL(endpoint).hostname.toLowerCase();
  if(host.endsWith(".notify.windows.com")){
   return await webpush.sendNotification(subscription,payload,{headers:{"X-WNS-Type":"wns/raw","Content-Type":"application/octet-stream"}});
  }
 }catch(e){
  if(!endpoint.startsWith("https://"))throw new Error("Push購読先URLが不正です。");
 }
 return await webpush.sendNotification(subscription,payload);
}
function jstClock(){return new Intl.DateTimeFormat("ja-JP",{timeZone:"Asia/Tokyo",hour:"2-digit",minute:"2-digit",hourCycle:"h23"}).format(new Date())}
function eventTime(body:string,occurredAt?:unknown){let at=typeof occurredAt==="string"?new Date(occurredAt):new Date(),now=Date.now();if(!Number.isFinite(at.getTime())||at.getTime()>now+300000||at.getTime()<now-7*86400000)at=new Date(now);return body+"（"+new Intl.DateTimeFormat("ja-JP",{timeZone:"Asia/Tokyo",hour:"2-digit",minute:"2-digit",hourCycle:"h23"}).format(at)+"）"}
async function verifyUser(req:Request){const h=req.headers.get("authorization")||"",m=h.match(/^Bearer\s+(.+)$/i);if(!m)throw new Response("ログインしてください。",{status:401});let p:any;try{({payload:p}=await jwtVerify(m[1],JWKS,{issuer:ISSUER,audience:"authenticated"}))}catch{throw new Response("認証トークンが無効です。",{status:401})}if(typeof p.sub!=="string")throw new Response("認証情報が不正です。",{status:401});if(typeof p.sid!=="string"||!p.sid)throw new Response("認証セッション情報が不正です。再ログインしてください。",{status:401});const {data:active,error:sessionError}=await db.from("auth_sessions").select("user_id").eq("user_id",p.sub).eq("refresh_token_hash",p.sid).is("revoked_at",null).gt("expires_at",new Date().toISOString()).maybeSingle();if(sessionError)throw sessionError;if(!active)throw new Response("別の端末でログインしたため、この端末のセッションは終了しました。",{status:401});const {data:u,error}=await db.from("app_users").select("id,is_admin,is_disabled").eq("id",p.sub).maybeSingle();if(error)throw error;if(!u||u.is_disabled)throw new Response("アカウントが無効です。",{status:403});return u}
async function verifyAdmin(req:Request,token:unknown){const u=await verifyUser(req);if(!u.is_admin)throw new Response("管理者権限がありません。",{status:403});if(typeof token!=="string"||!token)throw new Response("管理者パスワードの再確認が必要です。",{status:401});let p:any;try{({payload:p}=await jwtVerify(token,JWKS,{issuer:ISSUER,audience:"admin-step-up"}))}catch{throw new Response("管理者パスワードの確認期限が切れました。",{status:401})}if(p.purpose!=="admin_step_up"||p.sub!==u.id)throw new Response("管理者パスワード確認トークンが不正です。",{status:403});return u}
Deno.serve(async req=>{if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});if(req.method!=="POST")return bad("Method not allowed",405);if(req.headers.get("apikey")!==PUB)return bad("Unauthorized",401);let b:any;try{const reader=req.body?.getReader();if(!reader)return bad("リクエスト本文がありません。");const chunks:Uint8Array[]=[];let size=0;while(true){const {done,value}=await reader.read();if(done)break;size+=value.length;if(size>16384){await reader.cancel();return bad("リクエストが大きすぎます。",413);}chunks.push(value);}const raw=new Uint8Array(size);let offset=0;for(const chunk of chunks){raw.set(chunk,offset);offset+=chunk.length;}b=JSON.parse(new TextDecoder().decode(raw));}catch{return bad("リクエスト形式が不正です。")}
try{
if(b.action==="config"){if(!VAPID_PUBLIC_KEY)return bad("プッシュ通知の公開鍵が未設定です。",503);return out({public_key:VAPID_PUBLIC_KEY})}
if(b.action==="subscribe"){const u=await verifyUser(req),sub=b.subscription;if(!sub||!validEndpoint(sub.endpoint)||typeof sub.keys?.p256dh!=="string"||sub.keys.p256dh.length>200||typeof sub.keys?.auth!=="string"||sub.keys.auth.length>100)return bad("購読情報が不正です。");const {data:claimed,error}=await db.rpc("claim_push_subscription",{p_user_id:u.id,p_endpoint:sub.endpoint,p_subscription:sub});if(error)throw error;if(claimed!==true)return bad("この通知先は別のアカウントに登録されています。",409);return out({ok:true})}
if(b.action==="unsubscribe"){const u=await verifyUser(req),endpoint=String(b.endpoint||"");if(!endpoint.startsWith("https://"))return bad("購読先が不正です。");const {error}=await db.from("push_subscriptions").delete().eq("user_id",u.id).eq("endpoint",endpoint);if(error)throw error;return out({ok:true})}if(b.action==="group_message_event")return out({ok:true,notificationsDisabled:true,sent:0,notices:0});
if(b.action==="test_send"){const actor=await verifyAdmin(req,b.admin_password_token);const title=String(b.title||"").trim(),body=String(b.body||"").trim();if(!title||title.length>60||!body||body.length>300)return bad("通知内容を確認してください。");if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);const {data:rows,error}=await db.from("push_subscriptions").select("endpoint,subscription").eq("user_id",actor.id);if(error)throw error;let sent=0,failed=0,expired:string[]=[];for(const row of rows||[]){try{await sendWebPush(row.subscription,JSON.stringify({title,body,url:"./",tag:"study-motivate-test-"+crypto.randomUUID()}));sent++}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}if(expired.length)await db.from("push_subscriptions").delete().in("endpoint",expired);const {data:notice,error:noticeError}=await db.from("app_notices").insert({user_id:actor.id,title,body,notice_type:"announcement"}).select("id").single();if(noticeError)throw noticeError;return out({ok:true,sent,failed,subscribers:(rows||[]).length,notice_id:notice.id})}
if(b.action==="broadcast"){await verifyAdmin(req,b.admin_password_token);if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);const title=String(b.title||"").trim(),body=String(b.body||"").trim(),url=String(b.url||"./");if(!title||title.length>60||!body||body.length>300||!(url==="./"||url==="/"))return bad("通知内容を確認してください。");webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);const {data:rows,error}=await db.from("push_subscriptions").select("user_id,endpoint,subscription");if(error)throw error;let sent=0,failed=0,expired:string[]=[];for(let i=0;i<(rows||[]).length;i+=25){const batch=rows!.slice(i,i+25);const results=await Promise.all(batch.map(async row=>{try{await sendWebPush(row.subscription,JSON.stringify({title,body,url,tag:"study-motivate-update-"+crypto.randomUUID()}));sent++}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}));}if(expired.length){const {error:de}=await db.from("push_subscriptions").delete().in("endpoint",expired);if(de)console.error("expired subscription cleanup",de)}const {data:notice,error:noticeError}=await db.from("app_notices").insert({user_id:null,title,body,notice_type:"announcement"}).select("id").single();if(noticeError)throw noticeError;return out({ok:true,sent,failed,subscribers:rows.length,recipient_users:new Set((rows||[]).map((row:any)=>row.user_id).filter(Boolean)).size,removed:expired.length,notice_id:notice.id})}
if(b.action==="scheduled_create"){const actor=await verifyAdmin(req,b.admin_password_token);const title=String(b.title||"").trim(),body=String(b.body||"").trim(),url=String(b.url||"./"),when=new Date(b.scheduled_at);if(!title||title.length>60||!body||body.length>300||!Number.isFinite(when.getTime())||when.getTime()<Date.now()+60000||when.getTime()>Date.now()+365*86400000||!(url==="./"||url==="/"))return bad("通知内容または送信日時を確認してください。");const {data:row,error}=await db.from("scheduled_push_notifications").insert({created_by:actor.id,title,body,url,scheduled_at:when.toISOString()}).select("id,title,body,scheduled_at,status").single();if(error)throw error;return out({ok:true,...row})}
if(b.action==="scheduled_list"){await verifyAdmin(req,b.admin_password_token);const {data:rows,error}=await db.from("scheduled_push_notifications").select("id,title,body,url,scheduled_at,status,attempts,last_error,created_at").order("scheduled_at",{ascending:false}).limit(100);if(error)throw error;return out({notifications:rows||[]})}
if(b.action==="scheduled_cancel"){await verifyAdmin(req,b.admin_password_token);const id=String(b.id||"");if(!/^[0-9a-f-]{36}$/i.test(id))return bad("予約IDが不正です。");const {data:rows,error}=await db.from("scheduled_push_notifications").update({status:"cancelled",updated_at:new Date().toISOString()}).eq("id",id).eq("status","scheduled").select("id");if(error)throw error;if(!rows?.length)return bad("予約が見つからないか、すでに送信処理が始まっています。",409);return out({ok:true})}
if(b.action==="dispatch_scheduled"){
 const expected=Deno.env.get("PUSH_CRON_SECRET")||"",given=req.headers.get("x-cron-secret")||"";
 if(!expected||given!==expected)return bad("予約通知実行の認証に失敗しました。",401);
 if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);
 webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);
 const {data:due,error}=await db.rpc("claim_due_scheduled_push_notifications");if(error)throw error;
 let processed=0,sent=0,failed=0;
 for(const item of due||[]){
  processed++;let ok=true,errors:string[]=[];
  const {error:noticeError}=await db.from("app_notices").upsert({user_id:null,title:item.title,body:item.body,notice_type:"announcement",source_key:"scheduled-push:"+item.id},{onConflict:"source_key",ignoreDuplicates:true});
  if(noticeError){ok=false;errors.push("お知らせ保存: "+String(noticeError.message||noticeError).slice(0,120))}
  if(ok){
   const {data:rows,error:subscriptionError}=await db.from("push_subscriptions").select("endpoint,subscription");
   if(subscriptionError){ok=false;errors.push(subscriptionError.message)}
   else for(const row of rows||[]){
    const {data:previous,error:readError}=await db.from("scheduled_push_deliveries").select("status,attempts").eq("scheduled_push_id",item.id).eq("endpoint",row.endpoint).maybeSingle();
    if(readError){ok=false;errors.push("送信履歴取得: "+String(readError.message||readError).slice(0,120));continue}
    if(previous?.status==="sent"||previous?.status==="expired")continue;
    const attempts=(Number(previous?.attempts)||0)+1;
    try{
     const rawUrl=String(item.url||"./"),safeUrl=/^(\/|\.\/)/.test(rawUrl)&&!rawUrl.startsWith("//")&&!rawUrl.includes("\\")&&!/^[a-z][a-z0-9+.-]*:/i.test(rawUrl)?rawUrl:"./";
     await sendWebPush(row.subscription,JSON.stringify({title:item.title,body:item.body,url:safeUrl,tag:"study-motivate-scheduled-"+item.id}));
     const {error:writeError}=await db.from("scheduled_push_deliveries").upsert({scheduled_push_id:item.id,endpoint:row.endpoint,status:"sent",attempts,last_error:null,updated_at:new Date().toISOString()},{onConflict:"scheduled_push_id,endpoint"});
     if(writeError){ok=false;errors.push("送信履歴保存: "+String(writeError.message||writeError).slice(0,120))}else sent++;
    }catch(e:any){
     failed++;const expired=e?.statusCode===404||e?.statusCode===410;
     const {error:writeError}=await db.from("scheduled_push_deliveries").upsert({scheduled_push_id:item.id,endpoint:row.endpoint,status:expired?"expired":"failed",attempts,last_error:String(e?.message||"Push送信失敗").slice(0,300),updated_at:new Date().toISOString()},{onConflict:"scheduled_push_id,endpoint"});
     if(writeError){ok=false;errors.push("失敗履歴保存: "+String(writeError.message||writeError).slice(0,120))}
     if(expired){const {error:deleteError}=await db.from("push_subscriptions").delete().eq("endpoint",row.endpoint);if(deleteError){ok=false;errors.push("期限切れ購読削除: "+String(deleteError.message||deleteError).slice(0,120))}}else ok=false;
    }
   }
  }
  const {error:completeError}=await db.rpc("complete_scheduled_push_notification",{p_id:item.id,p_success:ok,p_error:errors.slice(0,3).join("; ").slice(0,800)});
  if(completeError)console.error("scheduled notification completion",item.id,completeError);
 }
 return out({ok:true,processed,sent,failed});
}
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
const planUserIds=[...new Set((plans||[]).map((x:any)=>x.user_id).filter(Boolean))],activePlanUserIds=new Set<string>();
for(let i=0;i<planUserIds.length;i+=200){
 const {data:activeUsers,error:activeError}=await db.from("app_users").select("id").in("id",planUserIds.slice(i,i+200)).eq("is_disabled",false);
 if(activeError)throw activeError;
 for(const user of activeUsers||[])activePlanUserIds.add(user.id);
}
const activePlans=(plans||[]).filter((plan:any)=>activePlanUserIds.has(plan.user_id));
webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);
let sent=0,failed=0,skipped=0,expired:string[]=[];
for(const plan of activePlans){
const {data:subs,error:subError}=await db.from("push_subscriptions").select("endpoint,subscription").eq("user_id",plan.user_id);
if(subError)throw subError;
if(!subs?.length){skipped++;continue}
const days=Math.max(0,Math.round((Date.parse(plan.test_date+"T00:00:00Z")-Date.parse(todayJst+"T00:00:00Z"))/86400000));
const title=days===0?"テスト当日":"テストまであと"+days+"日";
const body=eventTime(days===0?plan.test_name+"のテスト当日です。落ち着いて取り組みましょう。":plan.test_name+"まであと"+days+"日です。今日の学習を進めましょう。");
const {error:claimError}=await db.from("test_push_reminder_events").insert({user_id:plan.user_id,test_id:plan.test_id,reminder_date:todayJst});
if(claimError?.code==="23505"){skipped++;continue}
if(claimError)throw claimError;
let planFailed=false,planSent=0;
for(const row of subs){try{await sendWebPush(row.subscription,JSON.stringify({title,body,url:"./",tag:"study-motivate-test-"+plan.test_id+"-"+todayJst}));sent++;planSent++}catch(e:any){failed++;planFailed=true;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}
if(planFailed&&planSent===0){const {error:releaseError}=await db.from("test_push_reminder_events").delete().eq("user_id",plan.user_id).eq("test_id",plan.test_id).eq("reminder_date",todayJst);if(releaseError)console.error("test reminder retry marker cleanup",releaseError)}
}
if(expired.length){const {error}=await db.from("push_subscriptions").delete().in("endpoint",expired);if(error)console.error("expired test reminder cleanup",error)}
return out({ok:true,scheduled:activePlans.length,sent,failed,skipped:skipped+(plans||[]).length-activePlans.length,removed:expired.length},failed?503:200);
}
if(b.action==="admin_report_event"){
const actor=await verifyUser(req),reportId=String(b.report_id||"");
if(!/^[0-9a-f-]{36}$/i.test(reportId))return bad("報告IDが不正です。");
const {data:report,error:reportError}=await db.from("admin_reports").select("id,reporter_id,reporter_username,subject,status").eq("id",reportId).maybeSingle();
if(reportError)throw reportError;
if(!report||report.reporter_id!==actor.id)return bad("この報告の通知を送信する権限がありません。",403);
if(report.status!=="open")return bad("対応済みの報告には通知を送信できません。",409);
const {data:admins,error:adminsError}=await db.from("app_users").select("id").eq("is_admin",true).eq("is_disabled",false);
if(adminsError)throw adminsError;
const adminIds=[...new Set((admins||[]).map((x:any)=>x.id).filter(Boolean))];
if(!adminIds.length)return out({ok:true,sent:0,admins:0});
const {data:subscriptions,error:subscriptionError}=await db.from("push_subscriptions").select("endpoint,subscription").in("user_id",adminIds);
if(subscriptionError)throw subscriptionError;
if(!subscriptions?.length)return out({ok:true,sent:0,admins:adminIds.length});
if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);
webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);
const title="新しい管理者報告",body=String(report.reporter_username||"ユーザー")+"さんから報告が届きました。\n"+String(report.subject||"（件名なし）").slice(0,100),payload=JSON.stringify({title,body,url:"./",tag:"study-motivate-admin-report-"+reportId});
let sent=0,failed=0,expired:string[]=[];
for(const row of subscriptions){try{await sendWebPush(row.subscription,payload);sent++}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint);console.error("admin report push failed",{status_code:Number(e?.statusCode)||null})}}
if(expired.length){const {error:cleanupError}=await db.from("push_subscriptions").delete().in("endpoint",[...new Set(expired)]);if(cleanupError)console.error("expired admin report subscription cleanup",cleanupError)}
return out({ok:true,sent,failed,admins:adminIds.length},failed&&sent===0?503:200);
}
if(b.action==="group_mention_event"){
const actor=await verifyUser(req),groupId=String(b.group_id||""),messageId=String(b.message_id||"");
if(!/^[0-9a-f-]{36}$/i.test(groupId)||!/^[0-9a-f-]{36}$/i.test(messageId))return bad("メンション通知の指定が不正です。");
const [{data:message,error:messageError},{data:members,error:membersError}]=await Promise.all([
 db.from("group_messages").select("id,group_id,sender_id,message").eq("id",messageId).eq("group_id",groupId).maybeSingle(),
 db.from("group_members").select("user_id").eq("group_id",groupId)
]);
if(messageError)throw messageError;if(membersError)throw membersError;
if(!message||message.sender_id!==actor.id)return bad("このメッセージの通知を送信する権限がありません。",403);
const memberIds=[...new Set((members||[]).map((x:any)=>x.user_id).filter(Boolean))];
if(!memberIds.includes(actor.id))return bad("グループ参加者のみ通知を送信できます。",403);
const bodyText=String(message.message||"");
const mentioned=[...new Set([...bodyText.matchAll(/(?:^|[^A-Za-z0-9_])@([a-z0-9_]{3,20})(?![A-Za-z0-9_])/gi)].map((m:any)=>String(m[1]).toLowerCase()))].slice(0,20),allMention=/(?:^|[^A-Za-z0-9_])@all(?![A-Za-z0-9_])/i.test(bodyText);
if(!allMention&&!mentioned.length)return out({ok:true,mentions:0,notices:0,sent:0,failed:0});
let profilesQuery=db.from("profiles").select("id,username,display_name").in("id",memberIds);
if(!allMention)profilesQuery=profilesQuery.in("username",mentioned.filter((name:string)=>name!=="all"));
const [{data:profiles,error:profilesError},{data:group,error:groupError},{data:blocks,error:blocksError}]=await Promise.all([
 profilesQuery,
 db.from("study_groups").select("name").eq("id",groupId).maybeSingle(),
 db.from("blocks").select("blocker_id,blocked_id").or("blocker_id.eq."+actor.id+",blocked_id.eq."+actor.id)
]);
if(profilesError)throw profilesError;if(groupError)throw groupError;if(blocksError)throw blocksError;
const blocked=new Set((blocks||[]).flatMap((x:any)=>x.blocker_id===actor.id?[x.blocked_id]:x.blocked_id===actor.id?[x.blocker_id]:[]));
const targets=(profiles||[]).filter((p:any)=>(allMention||p.id!==actor.id)&&!blocked.has(p.id));
if(!targets.length)return out({ok:true,mentions:0,notices:0,sent:0,failed:0});
const targetIds=targets.map((x:any)=>x.id);
const [{data:enabledUsers,error:enabledError},{data:subscriptions,error:subscriptionError},{data:actorProfile,error:actorProfileError}]=await Promise.all([
 db.from("app_users").select("id").in("id",targetIds).eq("is_disabled",false),
 db.from("push_subscriptions").select("user_id,endpoint,subscription").in("user_id",targetIds),
 db.from("profiles").select("display_name,username").eq("id",actor.id).maybeSingle()
]);
if(enabledError)throw enabledError;if(subscriptionError)throw subscriptionError;if(actorProfileError)throw actorProfileError;
const enabledIds=new Set((enabledUsers||[]).map((x:any)=>x.id)),validTargets=targets.filter((x:any)=>enabledIds.has(x.id));
const subsByUser=new Map<string,any[]>();for(const sub of subscriptions||[]){const list=subsByUser.get(sub.user_id)||[];list.push(sub);subsByUser.set(sub.user_id,list)}
const actorName=String(actorProfile?.display_name||actorProfile?.username||"メンバー").slice(0,40),groupName=String(group?.name||"グループ").slice(0,40),preview=bodyText.replace(/\s+/g," ").slice(0,220);
let notices=0,sent=0,failed=0,expired:string[]=[],pushUnavailable=false,noSubscription=0;
const failures:any[]=[];
for(const target of validTargets){
 const title="グループチャットでメンションされました",noticeBody=allMention?actorName+"さんが「"+groupName+"」で全員にメンションしました。"+(preview?"\n"+preview:""):actorName+"さんが「"+groupName+"」で@"+target.username+"さんにメンションしました。"+(preview?"\n"+preview:""),sourceKey="group-mention:"+messageId+":"+target.id;
 const {error:noticeError}=await db.from("app_notices").upsert({user_id:target.id,title,body:noticeBody.slice(0,1900),notice_type:"system",source_key:sourceKey},{onConflict:"source_key",ignoreDuplicates:true});
 if(noticeError)throw noticeError;notices++;
 const subs=subsByUser.get(target.id)||[];if(!subs.length){noSubscription++;continue}
 if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY){pushUnavailable=true;continue}
 const {data:claim,error:claimError}=await db.from("group_mention_push_events").insert({message_id:messageId,recipient_id:target.id}).select("message_id").maybeSingle();
 if(claimError?.code==="23505")continue;if(claimError)throw claimError;if(!claim)continue;
 webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);
 let recipientSent=0,recipientFailed=0;
 const mentionPreview=preview.slice(0,120),mentionBody=allMention?actorName+"さんが「"+groupName+"」で全員にメンションしました。"+(mentionPreview?"\n「"+mentionPreview+"」":""):actorName+"さんが「"+groupName+"」であなたにメンションしました。"+(mentionPreview?"\n「"+mentionPreview+"」":"");const payload=JSON.stringify({title:"グループチャットのメンション",body:eventTime(mentionBody).slice(0,260),url:"./",tag:"study-motivate-mention-"+messageId+"-"+target.id});
 for(const sub of subs){
  try{await sendWebPush(sub.subscription,payload);sent++;recipientSent++}
  catch(e:any){
   failed++;recipientFailed++;
   const statusCode=Number(e?.statusCode)||0;
   let endpointHost="unknown";try{endpointHost=new URL(sub.endpoint).hostname}catch{}
   const detail=String(e?.body||e?.message||"Push service error").replace(/[\r\n]+/g," ").slice(0,220);
   failures.push({username:target.username,endpoint_host:endpointHost,status_code:statusCode||null,reason:detail});
   console.error("mention push delivery failed",{recipient_id:target.id,endpoint_host:endpointHost,status_code:statusCode||null,reason:detail});
   if(statusCode===404||statusCode===410)expired.push(sub.endpoint);
  }
 }
 if(recipientFailed>0&&recipientSent===0){const {error:releaseError}=await db.from("group_mention_push_events").delete().eq("message_id",messageId).eq("recipient_id",target.id);if(releaseError)console.error("mention retry marker cleanup",releaseError)}
}
if(expired.length){const {error:cleanupError}=await db.from("push_subscriptions").delete().in("endpoint",[...new Set(expired)]);if(cleanupError)console.error("expired mention subscription cleanup",cleanupError)}
return out({ok:true,mentions:validTargets.length,notices,sent,failed,no_subscription:noSubscription,push_unavailable:pushUnavailable,failures:failures.slice(0,20)});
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
const {data:targetUser,error:targetUserError}=await db.from("app_users").select("id").eq("id",targetId).eq("is_disabled",false).maybeSingle();
if(targetUserError)throw targetUserError;
if(!targetUser)return out({ok:true,sent:0,skipped:true});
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
for(const row of subscriptions){try{await sendWebPush(row.subscription,JSON.stringify({title,body,url:"./",tag:"study-motivate-group-action-"+requestId+"-"+stage}));sent++}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}
if(expired.length)await db.from("push_subscriptions").delete().in("endpoint",expired);
if(failed>0&&sent===0){const {error:releaseError}=await db.from("group_action_push_events").delete().eq("request_id",requestId).eq("stage",stage);if(releaseError)console.error("group action retry marker cleanup",releaseError)}
return out({ok:true,sent,failed},failed?503:200);
}
if(b.action==="timer_event"){const u=await verifyUser(req),event=String(b.event||"");const messages:any={five_minutes:{title:"学習タイマー",body:"設定時間の残り5分です。"},one_minute:{title:"学習タイマー",body:"設定時間の残り1分です。"},complete:{title:"学習タイマー終了",body:"設定した学習時間が終了しました。"},streak_risk:{title:"連続記録を守りましょう",body:"今日はまだ30分の学習に達していません。少しだけでも学習を進めてみましょう。"}};const milestone=event.match(/^milestone_(\d{2,4})$/);if(milestone&&Number(milestone[1])>=30&&Number(milestone[1])<=1440&&Number(milestone[1])%30===0)messages[event]={title:"学習の節目を達成",body:milestone[1]+"分の学習を達成しました。この調子で続けましょう。"};if(!messages[event])return bad("通知イベントが不正です。");const notificationBody=eventTime(messages[event].body,b.occurred_at);if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);const {data:rows,error}=await db.from("push_subscriptions").select("endpoint,subscription").eq("user_id",u.id);if(error)throw error;webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);let sent=0,failed=0,expired:string[]=[];for(const row of rows||[]){try{await sendWebPush(row.subscription,JSON.stringify({...messages[event],body:notificationBody,url:"./",tag:"study-motivate-timer-"+event+"-"+crypto.randomUUID()}));sent++}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}if(expired.length)await db.from("push_subscriptions").delete().in("endpoint",expired);return out({ok:true,sent,failed,title:messages[event].title,body:notificationBody})}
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
const payload=JSON.stringify({title:"フレンドが学習中",body:eventTime(senderName+"さんが今日の学習を30分以上行いました。"),url:"./",tag:"study-motivate-friend-study-"+actor.id+"-"+eventDate});
let sent=0,failed=0,expired:string[]=[];
for(let i=0;i<rows.length;i+=25){await Promise.all(rows.slice(i,i+25).map(async row=>{try{await sendWebPush(row.subscription,payload);sent++}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}))}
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
await sendWebPush(row.subscription,JSON.stringify({title:"連続記録を守りましょう",body:eventTime("昨日までの学習を今日もつなげましょう。今日はまだ30分に達していません。"),url:"./",tag:"study-motivate-streak-risk-"+profile.id+"-"+today}));
sent++;
}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}
}
}
if(expired.length){const {error:cleanupError}=await db.from("push_subscriptions").delete().in("endpoint",expired);if(cleanupError)console.error("expired streak push subscription cleanup",cleanupError)}
return out({ok:true,candidates:candidates.length,sent,failed,skipped,removed:expired.length},failed?503:200);
}
if(b.action==="automation_broadcast"){const expected=Deno.env.get("PUSH_AUTOMATION_SECRET")||"",given=req.headers.get("x-automation-secret")||"";if(!expected||given!==expected)return bad("自動通知の認証に失敗しました。",401);const title=String(b.title||"").trim(),body=String(b.body||"").trim();if(!title||title.length>60||!body||body.length>300)return bad("通知内容を確認してください。");if(!VAPID_PUBLIC_KEY||!VAPID_PRIVATE_KEY)return bad("VAPID鍵が未設定です。",503);webpush.setVapidDetails(VAPID_SUBJECT,VAPID_PUBLIC_KEY,VAPID_PRIVATE_KEY);const {data:rows,error}=await db.from("push_subscriptions").select("endpoint,subscription");if(error)throw error;let sent=0,failed=0,expired:string[]=[];for(const row of rows||[]){try{await sendWebPush(row.subscription,JSON.stringify({title,body,url:"./",tag:"study-motivate-lifecycle-"+crypto.randomUUID()}));sent++}catch(e:any){failed++;if(e?.statusCode===404||e?.statusCode===410)expired.push(row.endpoint)}}if(expired.length)await db.from("push_subscriptions").delete().in("endpoint",expired);const {error:noticeError}=await db.from("app_notices").insert({user_id:null,title,body,notice_type:"announcement"});if(noticeError)throw noticeError;return out({ok:true,sent,failed,removed:expired.length})}
return bad("Unknown action",400)
}catch(e){if(e instanceof Response)return out({error:await e.text()},e.status);const err=e as any,code=String(err?.code||""),message=String(err?.message||e||"unknown"),details=String(err?.details||""),hint=String(err?.hint||""),detailText=[message,details,hint].join(" ");console.error("push-notifications",{action:String(b?.action||"unknown"),code,message,details:err?.details||null,hint:err?.hint||null});if(b?.action==="group_mention_event"){let diagnosis="メンション通知処理でサーバーエラーが発生しました。";let objectName="";if(code==="42501"){const match=/(?:permission denied for table|table)\s+["']?([a-z0-9_.]+)/i.exec(detailText);objectName=match?.[1]||"";diagnosis="メンション通知のデータベース権限が不足しています"+(objectName?"（"+objectName+"）":"")+"。supabase/v1_12_11_migration.sqlを実行し、push-notificationsを再Deployしてください。";}else if((code==="42P01"||code==="42501")&&/group_mention_push_events/i.test(detailText)){diagnosis="メンション通知の配送履歴テーブルまたはservice_role権限が不足しています。supabase/v1_12_0_migration.sqlを確認してください。"}else if(code==="42P10"||/no unique or exclusion constraint/i.test(detailText)){diagnosis="お知らせsource_keyの一意インデックスが不足しています。supabase/v1_12_2_migration.sqlを実行してください。"}else if(code){diagnosis+=" DBエラーコード："+code+"。Edge Functionログに詳細を記録しました。"}return out({error:diagnosis,code,object:objectName||null,action:"group_mention_event",database_message:code==="42501"?message.slice(0,240):undefined},500)}return bad("プッシュ通知処理に失敗しました。Edge Functionログを確認してください。"+(code?"（"+code+"）":""),500)}

});
