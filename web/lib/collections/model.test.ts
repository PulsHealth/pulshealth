import { describe, expect, it } from "vitest";
import { batch, definition, metrics, NO_END, NO_NAME, NOT_GIVEN, OPEN_RETENTION, periodText, requestWords, retentionText, type CollectionRequest } from "./model";
import { classifyPath, decideAccounts } from "../accounts/policy";
const step = "HKQuantityTypeIdentifierStepCount";
const id = "70000000-0000-4000-8000-000000000001";
const record = { key:id, type:step, function:"raw", start:100, end:200, value:3, unit:"count" };
describe("collection contract",()=>{
 it("derives units from the generated vocabulary and rejects unsupported aggregate functions",()=>{
  expect(metrics([{type:step,function:"sum",required:true,unit:"wrong"}])[0].unit).toBe("count");
  expect(()=>metrics([{type:step,function:"average",required:true}])).toThrow();
  expect(()=>metrics([{type:"HKWorkoutTypeIdentifier",function:"raw",required:true}])).toThrow();
 });
 it("rejects identity metadata and invalid dates/units instead of silently acknowledging",()=>{
  for(const changes of [{metadata:{name:"private"}},{sourceName:"private"},{start:null},{end:0},{unit:"m"},{value:null}])
   expect(()=>batch({batchID:id,records:[{...record,...changes}],deletions:[]})).toThrow();
  expect(batch({batchID:id,records:[record],deletions:[id]}).records).toHaveLength(1);
 });
 it("rejects fine-grained values mislabeled as daily aggregates and permits DST days",()=>{
  const aggregate={key:`${step}:sum:100`,type:step,function:"sum",start:100,end:86_400_100,value:3,unit:"count"};
  expect(()=>batch({batchID:id,records:[{...aggregate,end:60_100}],deletions:[]})).toThrow();
  for(const hours of [23,24,25]) expect(batch({batchID:id,records:[{...aggregate,end:100+hours*3_600_000}],deletions:[]}).records).toHaveLength(1);
 });
 it("requires purpose, consent and finite bounds",()=>{
  expect(()=>definition({title:"",metrics:[]})).toThrow();
 });
 it("validates explicit ongoing windows without the relative duration limit",()=>{
  const now=Date.now(), d={title:"Study",organizer:"Example",kind:"study",purpose:"Example purpose",contact:"contact@example.org",consentText:"Consent",mode:"ongoing",historyDays:30,durationDays:90,retentionDays:90,metrics:[{type:step,function:"raw",required:true}],startAt:now-1000,endAt:now+730*86400000};
  expect(definition(d).endAt).toBe(d.endAt);
  expect(definition({...d,startAt:now+86400000}).startAt).toBe(now+86400000);
  for(const change of [{endAt:now-1},{startAt:d.endAt},{startAt:null},{endAt:undefined},{startAt:"123"},{startAt:1.5},{startAt:-1},{endAt:253402300800000},{mode:"once"}])
   expect(()=>definition({...d,...change})).toThrow();
 });
 it("accepts an ongoing request with no end date and says so to each reader",()=>{
  const startAt=Date.now(), d={title:"Club",organizer:"Example",kind:"general",purpose:"Example purpose",contact:"contact@example.org",consentText:"Consent",mode:"ongoing",historyDays:30,durationDays:90,retentionDays:90,metrics:[{type:step,function:"sum",required:true}],startAt,endAt:NO_END};
  expect(definition(d).endAt).toBe(NO_END);
  expect(periodText(startAt,NO_END,"until you stop")).toMatch(/^From .*, until you stop$/);
  expect(periodText(startAt,startAt+86400000,"until you stop")).not.toContain("stop");
 });
 it("accepts a request that sets no time for keeping data and nothing else past a year",()=>{
  const d={title:"Club",organizer:"No name given",kind:"general",purpose:NOT_GIVEN,contact:NOT_GIVEN,consentText:"Consent",mode:"ongoing",historyDays:30,durationDays:90,retentionDays:OPEN_RETENTION,metrics:[{type:step,function:"sum",required:true}]};
  expect(definition(d).retentionDays).toBe(OPEN_RETENTION);
  for(const retentionDays of [0,366,OPEN_RETENTION-1,OPEN_RETENTION+1,String(OPEN_RETENTION),null])
   expect(()=>definition({...d,retentionDays})).toThrow();
  expect(retentionText(OPEN_RETENTION)).toBe("Kept for: not specified");
  expect(retentionText(90)).toBe("Retained for 90 days after receipt");
 });
 it("keeps browser writes protected and exempts only exact machine paths",()=>{
  expect(classifyPath('/api/collections')).toBe('protected');
  expect(classifyPath('/api/native/collections')).toBe('oauth');
  expect(classifyPath('/api/sharing')).toBe('oauth');
  expect(classifyPath('/api/sharing/extra')).toBe('protected');
  expect(decideAccounts({pathname:'/api/collections',secure:true,sameOrigin:false,development:false})).toBe('cross-origin');
 });
});

describe("what someone without the app reads",()=>{
 const app:CollectionRequest={id,version:1,status:"open",listing:"private",title:"Request from Tim",organizer:"Tim",kind:"general",purpose:"Join my server!",contact:NOT_GIVEN,consentText:"",mode:"ongoing",historyDays:30,durationDays:90,retentionDays:OPEN_RETENTION,startAt:Date.UTC(2026,11,23,12),endAt:NO_END,metrics:[]};
 it("names who asks and leaves out what they left out",()=>{
  const words=requestWords(app);
  expect(words.name).toBe("Tim");
  expect(words.heading).toBe("Share your health data?");
  expect(requestWords({...app,mode:"once"}).heading).toBe("Share a copy of your health data?");
  expect(requestWords({...app,kind:"study"}).heading).toBe("Share your health data with this study?");
  expect(words.message).toBe("Join my server!");
  expect(words.facts.map(([name])=>name)).toEqual(["How often","Dates","Kept for"]);
  expect(words.facts[1][1]).toMatch(/2026, until you stop$/);
 });
 it("never shows the words the app writes for a missing name or message",()=>{
  const words=requestWords({...app,organizer:NO_NAME,title:"Request for health data",purpose:NOT_GIVEN});
  expect(JSON.stringify(words)).not.toMatch(/No name given|Not given/);
 });
 it("shows a title of its own, the contact and the days",()=>{
  const facts=Object.fromEntries(requestWords({...app,title:"Sleep study",contact:"lab@example.org",retentionDays:90}).facts);
  expect(facts).toMatchObject({Request:"Sleep study",Contact:"lab@example.org","Kept for":"90 days"});
 });
});
