package main

import (
	"compress/gzip"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strconv"
	"time"
)

// handleRecords is POST /v1/records (docs/protocol/records.md): uploads from
// Android and other platforms. The iPhone app's POST /v1/batches is untouched
// by it, down to the tables.
func (s *Server) handleRecords(w http.ResponseWriter, r *http.Request) {
	start := time.Now()
	if !s.acquireBatchSlot(r.Context()) {
		w.Header().Set("Retry-After", strconv.Itoa(batchRetryAfterSeconds))
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "too many batches in flight; retry shortly"})
		return
	}
	defer func() { <-s.batchSlots }()

	cr := &countingReader{r: http.MaxBytesReader(w, r.Body, maxWireBody)}
	refuse := func(status int, stage, message string) {
		s.log.Warn("records refused", "stage", stage, "err", message, "bytes", cr.n)
		writeJSON(w, status, map[string]string{"error": message})
		s.recordBatchRejection(r, status, "records-"+stage, message, cr.n)
	}

	var body io.Reader = cr
	switch enc := r.Header.Get("Content-Encoding"); enc {
	case "gzip":
		gz, err := gzip.NewReader(cr)
		if err != nil {
			refuse(http.StatusBadRequest, "gzip", "invalid gzip body: "+err.Error())
			return
		}
		defer gz.Close()
		body = gz
	case "", "identity":
	default:
		refuse(http.StatusBadRequest, "encoding", "unsupported Content-Encoding: "+enc)
		return
	}
	upload, err := parseRecords(http.MaxBytesReader(w, io.NopCloser(body), maxDecodedBody))
	if err != nil {
		refuse(batchParseStatus(err), "parse", err.Error())
		return
	}

	var ok bool
	if upload.UserID, ok = readUserID(w, r); !ok {
		return
	}
	if p, ok := principalFrom(r.Context()); ok {
		upload.DeviceTokenID, upload.Invited = p.tokenID, p.invited
	}

	// Not tied to the connection, for the reason given in handleBatch.
	ctx, cancel := context.WithTimeout(s.lifetime, insertDeadline)
	defer cancel()
	result, err := s.store.StoreRecords(ctx, upload, cr.n)
	switch {
	case errors.Is(err, errTokenOnOtherDevice):
		refuse(http.StatusForbidden, "identity", err.Error())
		return
	case errors.Is(err, errUploadIDTaken):
		refuse(http.StatusBadRequest, "identity", err.Error())
		return
	case err != nil:
		s.log.Error("records insert failed", "upload_id", upload.Header.UploadID, "err", err.Error())
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "insert failed"})
		s.recordBatchRejection(r, http.StatusInternalServerError, "records-insert", err.Error(), cr.n)
		return
	}
	s.log.Info("records ingested",
		"upload_id", upload.Header.UploadID, "user_id", upload.UserID, "token_id", upload.DeviceTokenID,
		"platform", upload.Header.Store.Platform, "client_version", upload.Header.ClientVersion,
		"records", len(upload.Records), "deletions", len(upload.Deletions), "result", json.RawMessage(result),
		"bytes", cr.n, "ms", time.Since(start).Milliseconds())
	writeJSON(w, http.StatusOK, result)
}
