package main

import (
	"context"
	"net/http"
	"time"
)

// GET /v1/ecg and GET /v1/medications: the two kinds of record people log or
// take on purpose, and ask about by date. An ECG is served as its result —
// Apple's classification and the average heart rate — without the voltage
// trace, which is thousands of numbers a reader of JSON has no use for.

const maxRecordDays = 366

// ECGEntry is one row of GET /v1/ecg.
type ECGEntry struct {
	UUID string `json:"uuid"`
	// The local calendar day the recording started on, and its instant.
	Date      string `json:"date"`
	Timestamp int64  `json:"timestamp"`
	// HealthKit's name for the result, e.g. sinusRhythm, atrialFibrillation,
	// inconclusiveLowHeartRate.
	Classification *string  `json:"classification"`
	AverageHR      *float64 `json:"averageHeartRate"`
	SymptomsStatus *string  `json:"symptomsStatus"`
	Source         *string  `json:"source"`
}

// MedicationDose is one row of GET /v1/medications.
type MedicationDose struct {
	UUID      string `json:"uuid"`
	Date      string `json:"date"`
	Timestamp int64  `json:"timestamp"`
	// The medication as the phone named it; null when it sent no name.
	Medication *string `json:"medication"`
	// taken, skipped, snoozed, ... as HealthKit names the log status.
	Status *string `json:"status"`
	// When the dose was due; null for one taken as needed.
	Scheduled    *int64   `json:"scheduled"`
	DoseQuantity *float64 `json:"doseQuantity"`
	DoseUnit     *string  `json:"doseUnit"`
}

// recordDays resolves [start, end) to the local days it overlaps, at most
// maxRecordDays of them, in the user's reporting zone.
func (st *Store) recordDays(ctx context.Context, userID string, start, end time.Time) (first, afterLast time.Time, loc *time.Location, err error) {
	loc, err = st.UserLocation(ctx, userID)
	if err != nil {
		return time.Time{}, time.Time{}, nil, err
	}
	first, afterLast, err = localDayBounds(start, end, loc)
	if err != nil {
		return time.Time{}, time.Time{}, nil, err
	}
	if days := calendarDays(first, afterLast); days > maxRecordDays {
		return time.Time{}, time.Time{}, nil, badRequestf("range covers %d days; at most %d days per request", days, maxRecordDays)
	}
	return first, afterLast, loc, nil
}

// ECGs returns the recordings that started on a local day overlapping
// [start, end), oldest first.
func (st *Store) ECGs(ctx context.Context, userID string, start, end time.Time) ([]ECGEntry, error) {
	first, afterLast, loc, err := st.recordDays(ctx, userID, start, end)
	if err != nil {
		return nil, err
	}
	rows, err := st.pool.Query(ctx, `
		SELECT e.uuid::text, e.start_ts, e.classification, e.average_hr_bpm, e.symptoms_status, NULLIF(s.name, '')
		FROM ecg_samples e
		LEFT JOIN sources s ON s.source_id = e.source_id
		WHERE e.user_id = $1
		  AND e.start_ts >= $2
		  AND e.start_ts < $3
		ORDER BY e.start_ts, e.uuid`, userID, first, afterLast)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	out := make([]ECGEntry, 0)
	for rows.Next() {
		var (
			e  ECGEntry
			ts time.Time
		)
		if err := rows.Scan(&e.UUID, &ts, &e.Classification, &e.AverageHR, &e.SymptomsStatus, &e.Source); err != nil {
			return nil, err
		}
		e.Date = ts.In(loc).Format("2006-01-02")
		e.Timestamp = ts.UnixMilli()
		out = append(out, e)
	}
	return out, rows.Err()
}

// Medications returns the dose events logged on a local day overlapping
// [start, end), oldest first.
func (st *Store) Medications(ctx context.Context, userID string, start, end time.Time) ([]MedicationDose, error) {
	first, afterLast, loc, err := st.recordDays(ctx, userID, start, end)
	if err != nil {
		return nil, err
	}
	rows, err := st.pool.Query(ctx, `
		SELECT uuid::text, start_ts, medication, status, scheduled_ts, dose_quantity, dose_unit
		FROM medication_dose_events
		WHERE user_id = $1
		  AND start_ts >= $2
		  AND start_ts < $3
		ORDER BY start_ts, uuid`, userID, first, afterLast)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	out := make([]MedicationDose, 0)
	for rows.Next() {
		var (
			d         MedicationDose
			ts        time.Time
			scheduled *time.Time
		)
		if err := rows.Scan(&d.UUID, &ts, &d.Medication, &d.Status, &scheduled, &d.DoseQuantity, &d.DoseUnit); err != nil {
			return nil, err
		}
		d.Date = ts.In(loc).Format("2006-01-02")
		d.Timestamp = ts.UnixMilli()
		if scheduled != nil {
			ms := scheduled.UnixMilli()
			d.Scheduled = &ms
		}
		out = append(out, d)
	}
	return out, rows.Err()
}

func (s *Server) handleECG(w http.ResponseWriter, r *http.Request) {
	start, end, err := parseRange(r)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": err.Error()})
		return
	}
	entries, err := s.store.ECGs(r.Context(), s.requestUser(r), start, end)
	if err != nil {
		s.writeStoreError(w, err, "ecg")
		return
	}
	writeJSON(w, http.StatusOK, map[string][]ECGEntry{"entries": entries})
}

func (s *Server) handleMedications(w http.ResponseWriter, r *http.Request) {
	start, end, err := parseRange(r)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": err.Error()})
		return
	}
	doses, err := s.store.Medications(r.Context(), s.requestUser(r), start, end)
	if err != nil {
		s.writeStoreError(w, err, "medications")
		return
	}
	writeJSON(w, http.StatusOK, map[string][]MedicationDose{"doses": doses})
}
