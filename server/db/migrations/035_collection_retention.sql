-- Daily totals are deleted when their request says, however often they are sent.
--
-- A phone computes every total again about once a month, and each of those
-- uploads used to restart the retention clock of the ones still stored and bring
-- back the ones already deleted. In a request with no end date, nothing was ever
-- deleted. Now a total keeps the time it first arrived, and one is no longer
-- stored once its day, or joining if that came later, is past retention. The
-- upload is still acknowledged, so the phone does not send it again and again.
CREATE OR REPLACE FUNCTION collections.upload(p_token bytea, p_batch uuid, p_digest text, p_records jsonb, p_deletions jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE e collections.enrollments; r collections.requests; v jsonb; m jsonb; old_digest text;
BEGIN
 SELECT * INTO e FROM collections.enrollments WHERE token_hash=p_token FOR UPDATE;
 IF NOT FOUND OR e.status<>'active' THEN RAISE EXCEPTION 'sharing inactive' USING ERRCODE='42501'; END IF;
 SELECT * INTO r FROM collections.requests WHERE id=e.request_id;
 IF floor(extract(epoch FROM now())*1000)<e.start_ms THEN
   RAISE EXCEPTION 'collection has not started' USING ERRCODE='42501'; END IF;
 IF r.status<>'open' OR floor(extract(epoch FROM now())*1000)>e.end_ms+604800000
 OR NOT EXISTS(SELECT 1 FROM auth.accounts WHERE user_id=e.user_id AND disabled_at IS NULL AND password_hash IS NOT NULL)
 OR NOT EXISTS(SELECT 1 FROM auth.accounts WHERE user_id=r.user_id AND disabled_at IS NULL AND password_hash IS NOT NULL) THEN
   RAISE EXCEPTION 'sharing ended' USING ERRCODE='42501'; END IF;
 IF jsonb_array_length(p_records)>5000 OR jsonb_array_length(p_deletions)>5000 OR p_digest !~ '^[a-f0-9]{64}$' THEN
   RAISE EXCEPTION 'invalid batch' USING ERRCODE='22023'; END IF;
 SELECT digest INTO old_digest FROM collections.receipts WHERE enrollment_id=e.id AND batch_id=p_batch;
 IF FOUND THEN
   IF old_digest<>p_digest THEN RAISE EXCEPTION 'batch conflict' USING ERRCODE='22023'; END IF;
   RETURN jsonb_build_object('batchID',p_batch,'digest',p_digest);
 END IF;
 FOR v IN SELECT value FROM jsonb_array_elements(p_records) LOOP
   SELECT value INTO m FROM jsonb_array_elements(e.metrics) WHERE value->>'type'=v->>'type'
     AND value->>'function'=v->>'function';
   IF NOT FOUND OR NOT (v ?& ARRAY['key','type','function','start','end'])
     OR jsonb_typeof(v->'start') IS DISTINCT FROM 'number' OR jsonb_typeof(v->'end') IS DISTINCT FROM 'number'
     OR (v->>'start')::bigint<e.start_ms OR (v->>'start')::bigint>=e.end_ms
     OR (v->>'end')::bigint<(v->>'start')::bigint OR (v->>'end')::bigint>e.end_ms
     OR (v->>'function'<>'raw' AND (v->>'end')::bigint-(v->>'start')::bigint NOT BETWEEN 82800000 AND 90000000)
     OR length(v->>'key') NOT BETWEEN 1 AND 240
     OR v - ARRAY['key','type','function','start','end','value','category','unit'] <> '{}'::jsonb
     OR (v->>'unit') IS DISTINCT FROM (m->>'unit') THEN
     RAISE EXCEPTION 'record outside approved scope' USING ERRCODE='22023'; END IF;
   IF v->>'function'='raw' THEN
     INSERT INTO collections.records(enrollment_id,user_id,record_key,payload) VALUES(e.id,e.user_id,v->>'key',v)
     ON CONFLICT(enrollment_id,record_key) DO NOTHING;
   ELSIF greatest((v->>'end')::bigint,floor(extract(epoch FROM e.consent_at)*1000)::bigint)
     +(r.definition->>'retentionDays')::bigint*86400000>floor(extract(epoch FROM now())*1000) THEN
     INSERT INTO collections.records(enrollment_id,user_id,record_key,payload) VALUES(e.id,e.user_id,v->>'key',v)
     ON CONFLICT(enrollment_id,record_key) DO UPDATE SET payload=EXCLUDED.payload;
   END IF;
 END LOOP;
 FOR v IN SELECT value FROM jsonb_array_elements(p_deletions) LOOP
   DELETE FROM collections.records WHERE enrollment_id=e.id AND record_key=v#>>'{}';
 END LOOP;
 INSERT INTO collections.receipts(enrollment_id,user_id,batch_id,digest) VALUES(e.id,e.user_id,p_batch,p_digest);
 UPDATE collections.enrollments SET last_received_at=now() WHERE id=e.id;
 RETURN jsonb_build_object('batchID',p_batch,'digest',p_digest);
END $$;

REVOKE ALL ON FUNCTION collections.upload(bytea,uuid,text,jsonb,jsonb) FROM PUBLIC;
