// Explicitly invoked device QA. Uses only the exact token in a root-only target file.
import fs from 'node:fs';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
import dotenv from 'dotenv';
import {createPool} from '../src/db.js';
import {securityBoundary,setAudience} from '../src/release-security.js';
import {requestFriend,respondFriend} from '../src/friendships.js';
import {createFeedService} from '../src/social-feed.js';
import {createSocialPush} from '../src/social-push.js';
import {sendSocialPush,sendRecognitionPush,sendMeetupPush,sendRecognitionReplyPush} from '../src/push-service.js';
import {createEventNotifications} from '../src/event-notifications.js';
dotenv.config({path:'/etc/coscircle/api.env',quiet:true});
const dir='/run/coscircle-device-push-qa';
const target=JSON.parse(fs.readFileSync(dir+'/target.json'));
const statePath=dir+'/state.json';
const pool=createPool();
const action=process.argv[2];
let state=fs.existsSync(statePath)?JSON.parse(fs.readFileSync(statePath)):null;
function save(){fs.writeFileSync(statePath,JSON.stringify(state),{mode:0o600});}
try {
 const [[recipient]]=await pool.execute('SELECT u.*,t.social_enabled,t.event_enabled FROM device_push_tokens t JOIN users u ON u.id=t.user_id WHERE t.token=?',[target.token]);
 assert(recipient,'Device must have an active registration');
 assert(recipient.is_admin || recipient.can_view_test_data || recipient.is_test_account,'Device account must be allowed to see isolated QA fixtures');
 await new Promise((resolve,reject)=>securityBoundary({get:()=>null},{set:()=>{}},()=>{
  setAudience(recipient);
  Promise.resolve().then(async()=>{
   if(action==='prepare'){
    assert(!state,'Do not create duplicate fixture sets');
    state={run:crypto.randomUUID(),recipientId:recipient.id};save();
    const [actor]=await pool.execute(`INSERT INTO users(provider,provider_user_id,public_code,nickname,onboarding_completed,is_test_account,can_view_test_data,session_token,session_expires_at)
     VALUES('device-push-qa',?,?,'[隔離QA] 推播測試夥伴',TRUE,TRUE,TRUE,?,DATE_ADD(UTC_TIMESTAMP(),INTERVAL 1 HOUR))`,[state.run,state.run,'sha256:'+crypto.randomBytes(32).toString('hex')]);
    state.actorId=actor.insertId;save();
    const [circle]=await pool.execute("INSERT INTO circles(owner_user_id,name,invite_code,invite_url,is_test_circle) VALUES(?,'[隔離QA] 裝置通知測試',?,'',TRUE)",[state.actorId,crypto.randomBytes(16).toString('hex')]);
    state.circleId=circle.insertId;save();
    await pool.execute('INSERT INTO circle_members(circle_id,user_id) VALUES(?,?),(?,?)',[state.circleId,state.actorId,state.circleId,state.recipientId]);
    const silent=createFeedService(pool);
    state.postId=(await silent.create(String(recipient.id),{body:'[隔離QA] Android 推播升級驗證，測試後移除',visibility:'circle',circleId:String(state.circleId)})).id;save();
    state.replyPostId=(await silent.create(String(state.actorId),{body:'[隔離QA] 留言回覆測試',visibility:'circle',circleId:String(state.circleId)})).id;save();
    state.parentId=(await silent.comment(String(recipient.id),state.replyPostId,{body:'[隔離QA] 回覆目標'})).id;save();
    const [event]=await pool.execute(`INSERT INTO events(source_key,source_type,source_name,category,name,start_date,end_date,venue,description,status,is_test_event)
      VALUES(?,3,'隔離裝置測試','其他','[隔離QA] 裝置推播測試',DATE(CONVERT_TZ(UTC_TIMESTAMP(),'+00:00','+08:00')),DATE(CONVERT_TZ(UTC_TIMESTAMP(),'+00:00','+08:00')),'測試示意地點','非真實活動；測試完成後移除','approved',TRUE)`,['device-push-qa:'+state.run]);
    state.eventId=event.insertId;save();
    await pool.execute("INSERT INTO event_bookings(event_id,user_id,day_index,role) VALUES(?,?,1,'self'),(?,?,1,'self')",[state.eventId,state.actorId,state.eventId,recipient.id]);
    console.log(JSON.stringify({prepared:true,postId:state.postId,replyPostId:state.replyPostId,eventId:state.eventId}));return;
   }
   assert(state && Number(state.recipientId)===Number(recipient.id));
   if(action==='cleanup'){
    for(const id of [state.postId,state.replyPostId].filter(Boolean))await pool.execute('DELETE FROM social_posts WHERE id=? AND circle_id=?',[id,state.circleId]);
    if(state.eventId)await pool.execute('DELETE FROM events WHERE id=? AND is_test_event=TRUE AND source_key=?',[state.eventId,'device-push-qa:'+state.run]);
    if(state.circleId)await pool.execute('DELETE FROM circles WHERE id=? AND is_test_circle=TRUE',[state.circleId]);
    if(state.actorId)await pool.execute("DELETE FROM users WHERE id=? AND provider='device-push-qa' AND provider_user_id=?",[state.actorId,state.run]);
    fs.unlinkSync(statePath);console.log(JSON.stringify({cleaned:true}));return;
   }
   const results=[];
   const notify=createSocialPush(pool,async payload=>{
    const tokens=payload.tokens.filter(token=>token===target.token);
    if(!tokens.length)return {successCount:0,failureCount:0,invalidTokens:[]};
    const result=await sendSocialPush({...payload,tokens});
    results.push({type:payload.type,sent:result.successCount,failed:result.failureCount});return result;
   });
   const restrictEventSender=(type,send)=>async payload=>{
    const tokens=payload.tokens.filter(token=>token===target.token);
    const result=tokens.length?await send({...payload,tokens}):{successCount:0,failureCount:0,invalidTokens:[]};
    results.push({type,sent:result.successCount,failed:result.failureCount});return result;
   };
   const eventNotifications=createEventNotifications(pool,{
    sendMeetupPush:restrictEventSender('meetup_created',sendMeetupPush),
    sendRecognitionReplyPush:restrictEventSender('recognition_response',sendRecognitionReplyPush),
   });
   const feed=createFeedService(pool,{notify});
   if(action==='friend_invite'){
    await pool.execute('DELETE FROM friendships WHERE user_low_id=LEAST(?,?) AND user_high_id=GREATEST(?,?)',[state.actorId,recipient.id,state.actorId,recipient.id]);
    await requestFriend(pool,state.actorId,recipient.id,{introduction:'[隔離QA] 這台手機的通知測試，完成後移除'},{notify});
   }else if(action==='friend_accepted'){
    await pool.execute('DELETE FROM friendships WHERE user_low_id=LEAST(?,?) AND user_high_id=GREATEST(?,?)',[state.actorId,recipient.id,state.actorId,recipient.id]);
    await requestFriend(pool,recipient.id,state.actorId,{introduction:'[隔離QA] 同意通知測試'});
    const [[invite]]=await pool.execute('SELECT id FROM friendships WHERE requester_id=? AND recipient_id=?',[recipient.id,state.actorId]);
    await respondFriend(pool,state.actorId,invite.id,'accept',{notify});
   }else if(action==='like'){
    await feed.like(String(state.actorId),state.postId,false);
    await feed.like(String(state.actorId),state.postId,true);
   }else if(action==='comment')await feed.comment(String(state.actorId),state.postId,{body:'[隔離QA] 留言推播測試'});
   else if(action==='reply')await feed.comment(String(state.actorId),state.replyPostId,{body:'[隔離QA] 回覆推播測試',parentId:state.parentId});
   else if(action==='meetup_created'){
    const [m]=await pool.execute("INSERT INTO event_meeting_points(event_id,circle_id,creator_user_id,latitude,longitude,description,meet_at) VALUES(?,?,?,25.033,121.565,'[隔離QA] 示意集合點',DATE_ADD(UTC_TIMESTAMP(),INTERVAL 30 MINUTE))",[state.eventId,state.circleId,state.actorId]);
    await eventNotifications.meetupCreated({meetupId:m.insertId,eventId:state.eventId,circleId:state.circleId,creatorUserId:state.actorId});
   }else if(action==='recognition_request'){
    const [r]=await pool.execute("INSERT INTO event_recognition_requests(event_id,day_index,requester_user_id,target_user_id,status,expires_at) VALUES(?,1,?,?,'pending',DATE_ADD(UTC_TIMESTAMP(),INTERVAL 5 MINUTE))",[state.eventId,state.actorId,recipient.id]);
    const [tokens]=await pool.execute("SELECT t.token FROM device_push_tokens t JOIN users u ON u.id=t.user_id WHERE t.token=? AND t.user_id=? AND t.event_enabled=TRUE AND u.session_expires_at>UTC_TIMESTAMP() AND u.account_status='active'",[target.token,recipient.id]);
    await restrictEventSender('recognition_request',sendRecognitionPush)({tokens:tokens.map(t=>t.token),requestId:r.insertId,eventId:state.eventId,dayIndex:1,requesterName:'[隔離QA] 推播測試夥伴'});
   }else if(action==='recognition_response'){
    const [r]=await pool.execute("INSERT INTO event_recognition_requests(event_id,day_index,requester_user_id,target_user_id,status,response_message,expires_at,responded_at) VALUES(?,1,?,?,'accepted','快來',DATE_ADD(UTC_TIMESTAMP(),INTERVAL 5 MINUTE),UTC_TIMESTAMP())",[state.eventId,recipient.id,state.actorId]);
    await eventNotifications.recognitionResponded({requestId:r.insertId,targetUserId:state.actorId,status:'accepted'});
   }else throw Error('Unknown QA action');
   console.log(JSON.stringify({action,socialEnabled:Boolean(recipient.social_enabled),eventEnabled:Boolean(recipient.event_enabled),deliveries:results}));
  }).then(resolve,reject);
 }));
}finally{await pool.end();}
