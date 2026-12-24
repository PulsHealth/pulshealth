import { describe, expect, it } from "vitest";
import { batch, COLLECTION_TYPES, definition, DEVICES, INTERVALS, metricKey, metrics, metricText, NO_END, NO_NAME, NOT_GIVEN, OPEN_RETENTION, periodText, requestWords, retentionText, type CollectionRequest } from "./model";
import fixture from "./periods.fixture.json";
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
 it("takes every value of every type for every period and device",()=>{
  const hours={hour:1,day:24,week:168,month:744};
  for(const t of COLLECTION_TYPES) for(const fn of t.allowedAggregateFunctions) for(const interval of [undefined,...INTERVALS]) for(const devices of [undefined,...DEVICES]) {
   const asked={type:t.identifier,function:fn,...(interval&&{interval}),...(devices&&{devices})};
   const [m]=metrics([{...asked,required:true}]);
   expect(m).toEqual({...asked,required:true,unit:fn==="duration"?"s":t.unit});
   const row={...asked,key:`${metricKey(m)}:0`,start:0,end:hours[interval??"day"]*3_600_000,value:1,unit:m.unit};
   expect(batch({batchID:id,records:[row],deletions:[]}).records).toEqual([{...row,category:null}]);
  }
 });
 it("reads every period as the app writes it (CollectionTests.swift)",()=>{
  expect(fixture.metrics).toHaveLength(96);
  for(const m of fixture.metrics) expect(metrics([m])).toEqual([m]);
  expect(batch({batchID:id,records:fixture.records,deletions:[]}).records).toEqual(fixture.records);
 });
 it("writes a day and all devices as requests from before the others did",()=>{
  expect(metrics([{type:step,function:"sum",required:true,interval:"day",devices:"all"}])).toEqual([{type:step,function:"sum",required:true,unit:"count"}]);
  expect(metricKey({type:step,function:"sum"})).toBe(`${step}:sum`);
 });
 it("asks one type for several values but never twice for the same",()=>{
  const sum={type:step,function:"sum",required:true};
  expect(metrics([sum,{...sum,interval:"month"},{...sum,interval:"month",devices:"watch"}])).toHaveLength(3);
  expect(()=>metrics([sum,{...sum,interval:"day"}])).toThrow("duplicate");
  for(const change of [{interval:"minute"},{interval:"year"},{interval:1},{devices:"ipad"},{function:"raw",interval:"month"},{function:"raw",devices:"watch"}])
   expect(()=>metrics([{...sum,...change}])).toThrow("Unsupported");
 });
 it("refuses a value of another period than it says",()=>{
  const start=1_800_000_000_000,row=(interval:string|undefined,hours:number)=>({key:`${[step,"sum",interval].filter(Boolean).join(":")}:${start}`,type:step,function:"sum",...(interval&&{interval}),start,end:start+hours*3_600_000,value:1,unit:"count"});
  const send=(r:object)=>batch({batchID:id,records:[r],deletions:[]});
  for(const [interval,hours] of [["hour",24],["week",24],["month",168],[undefined,1],[undefined,744],["month",24*27],["month",24*32]] as const) expect(()=>send(row(interval,hours))).toThrow("complete period");
  for(const [interval,hours] of [["week",167],["week",169],["month",24*28-1],["month",24*31+1]] as const) expect(send(row(interval,hours)).records).toHaveLength(1);
  expect(()=>send({...row("month",744),key:`${step}:sum:${start}`})).toThrow("key");
 });
 it("needs dates that can hold the longest period",()=>{
  const d={title:"A",organizer:"B",kind:"general",purpose:"C",contact:"D",consentText:"E",mode:"once",historyDays:30,durationDays:90,retentionDays:90,metrics:[{type:step,function:"sum",required:true,interval:"month"}]};
  expect(()=>definition(d)).toThrow("at least 32 days for a monthly value");
  expect(definition({...d,historyDays:32}).metrics[0].interval).toBe("month");
  const startAt=Date.now(); expect(definition({...d,mode:"ongoing",startAt,endAt:NO_END}).endAt).toBe(NO_END);
  expect(()=>definition({...d,mode:"ongoing",startAt,endAt:startAt+7*86400000,metrics:[{...d.metrics[0],interval:"week"}]})).toThrow("weekly");
 });
 it("says what is sent as the app does",()=>{
  expect(metricText({function:"raw"})).toBe("Every reading");
  expect(metricText({function:"average"})).toBe("One average a day");
  expect(metricText({function:"average",interval:"month"})).toBe("One average a month");
  expect(metricText({function:"max",interval:"hour",devices:"watch"})).toBe("The highest of each hour from Apple Watch");
  expect(metricText({function:"duration",interval:"week"})).toBe("Time covered each week");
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
