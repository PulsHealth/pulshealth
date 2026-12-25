package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"sort"
	"strconv"

	"github.com/modelcontextprotocol/go-sdk/mcp"
)

// ECG results and logged medication doses.

// ECGEntry is one entry of GET /v1/ecg.
type ECGEntry struct {
	Date           string   `json:"date"`
	Timestamp      int64    `json:"timestamp"`
	Classification *string  `json:"classification"`
	AverageHR      *float64 `json:"averageHeartRate"`
	SymptomsStatus *string  `json:"symptomsStatus"`
	Source         *string  `json:"source"`
}

// MedicationDose is one entry of GET /v1/medications.
type MedicationDose struct {
	Date         string   `json:"date"`
	Timestamp    int64    `json:"timestamp"`
	Medication   *string  `json:"medication"`
	Status       *string  `json:"status"`
	Scheduled    *int64   `json:"scheduled"`
	DoseQuantity *float64 `json:"doseQuantity"`
	DoseUnit     *string  `json:"doseUnit"`
}

// maxListedDoses caps the doses listed one by one: a year of a few daily
// medications is thousands of rows, and by_medication already answers.
const maxListedDoses = 300

// getNewer reads an endpoint an older product API does not have. Its 404
// means "update the API", not "no data".
func (c *APIClient) getNewer(ctx context.Context, path string, startMS, endMS int64, out any) error {
	err := c.get(ctx, path, url.Values{
		"start": {strconv.FormatInt(startMS, 10)},
		"end":   {strconv.FormatInt(endMS, 10)},
	}, out)
	var apiErr *APIError
	if errors.As(err, &apiErr) && apiErr.Status == http.StatusNotFound {
		return fmt.Errorf("this PulsHealth server is too old to answer that: its product API has no %s; update the server", path)
	}
	return err
}

// ECGs is GET /v1/ecg?start=ms&end=ms.
func (c *APIClient) ECGs(ctx context.Context, startMS, endMS int64) ([]ECGEntry, error) {
	var out struct {
		Entries []ECGEntry `json:"entries"`
	}
	err := c.getNewer(ctx, "/v1/ecg", startMS, endMS, &out)
	return out.Entries, err
}

// Medications is GET /v1/medications?start=ms&end=ms.
func (c *APIClient) Medications(ctx context.Context, startMS, endMS int64) ([]MedicationDose, error) {
	var out struct {
		Doses []MedicationDose `json:"doses"`
	}
	err := c.getNewer(ctx, "/v1/medications", startMS, endMS, &out)
	return out.Doses, err
}

type ecgsOutput struct {
	UserID     string     `json:"user_id,omitempty"`
	TimeZone   string     `json:"time_zone"`
	StartDate  string     `json:"start_date"`
	EndDate    string     `json:"end_date"`
	Recordings []ecgEntry `json:"recordings"`
}

type ecgEntry struct {
	Timestamp      string   `json:"timestamp"`
	Classification *string  `json:"classification,omitempty"`
	AverageHR      *float64 `json:"average_heart_rate_bpm,omitempty"`
	Symptoms       *string  `json:"symptoms,omitempty"`
	Source         *string  `json:"source,omitempty"`
}

func (s *service) getECGs(ctx context.Context, req *mcp.CallToolRequest, in rangeInput) (*mcp.CallToolResult, any, error) {
	s = s.forContext(ctx)
	win, err := newDayWindow(in.StartDate, in.EndDate, s.location(), maxDaysPerCall)
	if err != nil {
		return nil, nil, err
	}
	api, userID, err := s.scope(req, in.User)
	if err != nil {
		return nil, nil, err
	}
	entries, err := api.ECGs(ctx, win.StartMS, win.EndMS)
	if err != nil {
		return nil, nil, err
	}
	out := ecgsOutput{UserID: userID, TimeZone: s.location().String(), StartDate: win.StartDate, EndDate: win.EndDate,
		Recordings: make([]ecgEntry, 0, len(entries))}
	for _, e := range entries {
		out.Recordings = append(out.Recordings, ecgEntry{
			Timestamp:      formatInstant(e.Timestamp, s.location()),
			Classification: e.Classification,
			AverageHR:      round4Ptr(e.AverageHR),
			Symptoms:       e.SymptomsStatus,
			Source:         e.Source,
		})
	}
	return jsonResult(out)
}

type medicationsOutput struct {
	UserID       string              `json:"user_id,omitempty"`
	TimeZone     string              `json:"time_zone"`
	StartDate    string              `json:"start_date"`
	EndDate      string              `json:"end_date"`
	ByMedication []medicationSummary `json:"by_medication"`
	Doses        []doseEntry         `json:"doses"`
	// Older doses not listed, when there are too many; by_medication
	// always counts them all.
	DosesOmitted int `json:"doses_omitted,omitempty"`
}

// medicationSummary counts one medication's doses by how they were logged.
type medicationSummary struct {
	Medication string         `json:"medication"`
	Statuses   map[string]int `json:"statuses"`
}

type doseEntry struct {
	Medication   string   `json:"medication"`
	Status       string   `json:"status"`
	Timestamp    string   `json:"timestamp"`
	Scheduled    *string  `json:"scheduled,omitempty"`
	DoseQuantity *float64 `json:"dose_quantity,omitempty"`
	DoseUnit     *string  `json:"dose_unit,omitempty"`
}

func orUnknown(v *string) string {
	if v == nil || *v == "" {
		return "unknown"
	}
	return *v
}

func (s *service) getMedications(ctx context.Context, req *mcp.CallToolRequest, in rangeInput) (*mcp.CallToolResult, any, error) {
	s = s.forContext(ctx)
	win, err := newDayWindow(in.StartDate, in.EndDate, s.location(), maxDaysPerCall)
	if err != nil {
		return nil, nil, err
	}
	api, userID, err := s.scope(req, in.User)
	if err != nil {
		return nil, nil, err
	}
	doses, err := api.Medications(ctx, win.StartMS, win.EndMS)
	if err != nil {
		return nil, nil, err
	}
	out := medicationsOutput{UserID: userID, TimeZone: s.location().String(), StartDate: win.StartDate, EndDate: win.EndDate,
		ByMedication: []medicationSummary{}, Doses: make([]doseEntry, 0, len(doses))}
	counts := map[string]map[string]int{}
	for i, d := range doses {
		name, status := orUnknown(d.Medication), orUnknown(d.Status)
		if counts[name] == nil {
			counts[name] = map[string]int{}
		}
		counts[name][status]++
		if i < len(doses)-maxListedDoses { // oldest first: list the newest
			out.DosesOmitted++
			continue
		}
		out.Doses = append(out.Doses, doseEntry{
			Medication: name, Status: status,
			Timestamp:    formatInstant(d.Timestamp, s.location()),
			Scheduled:    formatInstantPtr(d.Scheduled, s.location()),
			DoseQuantity: round4Ptr(d.DoseQuantity),
			DoseUnit:     d.DoseUnit,
		})
	}
	for name, statuses := range counts {
		out.ByMedication = append(out.ByMedication, medicationSummary{Medication: name, Statuses: statuses})
	}
	sort.Slice(out.ByMedication, func(i, j int) bool { return out.ByMedication[i].Medication < out.ByMedication[j].Medication })
	return jsonResult(out)
}
