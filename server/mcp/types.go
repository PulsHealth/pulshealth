package main

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"
)

// Tools take types by their full HealthKit identifier or by a plain name:
// "StepCount", "steps", "resting heart rate". People ask in plain words and
// a model that shortens an identifier used to be told the data was missing,
// which reads as "you have no steps".

const (
	quantityPrefix = "HKQuantityTypeIdentifier"
	categoryPrefix = "HKCategoryTypeIdentifier"
	typeSuffix     = "TypeIdentifier"
)

// typeAliases are everyday names that are not simply a shortened identifier.
// Keys are typeKey'd.
var typeAliases = map[string][]string{
	"steps":                {quantityPrefix + "StepCount"},
	"weight":               {quantityPrefix + "BodyMass"},
	"bodyweight":           {quantityPrefix + "BodyMass"},
	"bmi":                  {quantityPrefix + "BodyMassIndex"},
	"bodyfat":              {quantityPrefix + "BodyFatPercentage"},
	"pulse":                {quantityPrefix + "HeartRate"},
	"rhr":                  {quantityPrefix + "RestingHeartRate"},
	"hrv":                  {quantityPrefix + "HeartRateVariabilitySDNN"},
	"heartratevariability": {quantityPrefix + "HeartRateVariabilitySDNN"},
	"walkingheartrate":     {quantityPrefix + "WalkingHeartRateAverage"},
	"heartraterecovery":    {quantityPrefix + "HeartRateRecoveryOneMinute"},
	"spo2":                 {quantityPrefix + "OxygenSaturation"},
	"bloodoxygen":          {quantityPrefix + "OxygenSaturation"},
	"cardiofitness":        {quantityPrefix + "VO2Max"},
	"breathingrate":        {quantityPrefix + "RespiratoryRate"},
	"activeenergy":         {quantityPrefix + "ActiveEnergyBurned"},
	"activecalories":       {quantityPrefix + "ActiveEnergyBurned"},
	"restingenergy":        {quantityPrefix + "BasalEnergyBurned"},
	"basalenergy":          {quantityPrefix + "BasalEnergyBurned"},
	"exercise":             {quantityPrefix + "AppleExerciseTime"},
	"exercisetime":         {quantityPrefix + "AppleExerciseTime"},
	"exerciseminutes":      {quantityPrefix + "AppleExerciseTime"},
	"standtime":            {quantityPrefix + "AppleStandTime"},
	"walkingdistance":      {quantityPrefix + "DistanceWalkingRunning"},
	"runningdistance":      {quantityPrefix + "DistanceWalkingRunning"},
	"cyclingdistance":      {quantityPrefix + "DistanceCycling"},
	"swimmingdistance":     {quantityPrefix + "DistanceSwimming"},
	"flights":              {quantityPrefix + "FlightsClimbed"},
	"stairs":               {quantityPrefix + "FlightsClimbed"},
	"daylight":             {quantityPrefix + "TimeInDaylight"},
	"wristtemperature":     {quantityPrefix + "AppleSleepingWristTemperature"},
	"bloodsugar":           {quantityPrefix + "BloodGlucose"},
	"glucose":              {quantityPrefix + "BloodGlucose"},
	"bloodpressure":        {quantityPrefix + "BloodPressureSystolic", quantityPrefix + "BloodPressureDiastolic"},
	"water":                {quantityPrefix + "DietaryWater"},
	"caffeine":             {quantityPrefix + "DietaryCaffeine"},
	"protein":              {quantityPrefix + "DietaryProtein"},
	"carbs":                {quantityPrefix + "DietaryCarbohydrates"},
	"caloriesconsumed":     {quantityPrefix + "DietaryEnergyConsumed"},
	"sleep":                {categoryPrefix + "SleepAnalysis"},
	"workout":              {"HKWorkoutTypeIdentifier"},
	"workouts":             {"HKWorkoutTypeIdentifier"},
	"activityrings":        {"HKActivitySummaryTypeIdentifier"},
	"rings":                {"HKActivitySummaryTypeIdentifier"},
	"ecg":                  {"HKDataTypeIdentifierElectrocardiogram"},
	"stateofmind":          {"HKDataTypeIdentifierStateOfMind"},
	"mood":                 {"HKDataTypeIdentifierStateOfMind"},
	"medications":          {medicationType},
}

const medicationType = "HKMedicationDoseEventTypeIdentifierMedicationDoseEvent"

// ownTool names the tool for a type the daily and raw-sample tools have no
// good answer for.
var ownTool = map[string]string{
	categoryPrefix + "SleepAnalysis":        "get_sleep",
	"HKWorkoutTypeIdentifier":               "list_workouts or get_workout_totals",
	"HKActivitySummaryTypeIdentifier":       "get_activity_rings",
	"HKDataTypeIdentifierElectrocardiogram": "get_ecgs",
	"HKDataTypeIdentifierStateOfMind":       "get_state_of_mind",
	medicationType:                          "get_medications",
}

// typeKey reduces a name to its lower-case letters and digits, without the
// HealthKit wrapping: "HKQuantityTypeIdentifierStepCount", "StepCount" and
// "step count" are all "stepcount".
func typeKey(name string) string {
	if strings.HasPrefix(name, "HK") {
		if i := strings.Index(name, typeSuffix); i >= 0 {
			if rest := name[i+len(typeSuffix):]; rest != "" {
				name = rest
			} else {
				name = name[2:i]
			}
		}
	}
	return strings.Map(func(r rune) rune {
		switch {
		case r >= 'A' && r <= 'Z':
			return r + ('a' - 'A')
		case r >= 'a' && r <= 'z', r >= '0' && r <= '9':
			return r
		}
		return -1
	}, name)
}

// cleanTypes trims and drops empties and duplicates.
func cleanTypes(types []string) []string {
	out := make([]string, 0, len(types))
	for _, t := range types {
		if t = strings.TrimSpace(t); t != "" && !slices.Contains(out, t) {
			out = append(out, t)
		}
	}
	return out
}

// resolveTypes turns what a caller named into HealthKit identifiers. A full
// identifier passes through unchecked, so the usual call costs no lookup;
// any other name is matched against the everyday names and then against the
// types this person has data for. One that matches nothing is an error with
// the nearest names, never a quiet "missing".
func (s *service) resolveTypes(ctx context.Context, api *APIClient, names []string) ([]string, error) {
	names = cleanTypes(names)
	if len(names) == 0 {
		return nil, errors.New("types must name at least one data type, e.g. StepCount or HKQuantityTypeIdentifierStepCount")
	}
	if len(names) > maxTypesPerCall {
		return nil, tooManyTypes(len(names))
	}
	var catalog []CatalogType
	loaded := false
	out := make([]string, 0, len(names))
	for _, name := range names {
		if strings.HasPrefix(name, "HK") {
			out = append(out, name)
			continue
		}
		key := typeKey(name)
		if ids, ok := typeAliases[key]; ok {
			out = append(out, ids...)
			continue
		}
		if !loaded {
			var err error
			if catalog, err = api.CatalogTypes(ctx); err != nil {
				return nil, err
			}
			loaded = true
		}
		id, near := matchType(key, catalog)
		if id == "" {
			msg := fmt.Sprintf("%q matches no data type this person has data for", name)
			if len(near) > 0 {
				msg += "; the nearest are " + strings.Join(near, ", ")
			}
			return nil, errors.New(msg + ". list_available_types lists them all")
		}
		out = append(out, id)
	}
	out = cleanTypes(out)
	if len(out) > maxTypesPerCall {
		return nil, tooManyTypes(len(out))
	}
	return out, nil
}

func tooManyTypes(n int) error {
	return fmt.Errorf("types names %d data types; at most %d per call — split them across calls", n, maxTypesPerCall)
}

// matchType finds key in the catalog, or up to five names that contain it or
// are contained in it.
func matchType(key string, catalog []CatalogType) (string, []string) {
	var near []string
	for _, t := range catalog {
		k := typeKey(t.Identifier)
		if k == key {
			return t.Identifier, nil
		}
		if len(near) < 5 && len(key) >= 3 && (strings.Contains(k, key) || strings.Contains(key, k)) {
			near = append(near, t.Identifier)
		}
	}
	return "", near
}

// hintsFor points at the right tool for each missing type that has its own.
func hintsFor(missing []string) []string {
	var hints []string
	for _, t := range missing {
		if tool, ok := ownTool[t]; ok {
			hints = append(hints, fmt.Sprintf("%s has its own tool: %s", t, tool))
		}
	}
	return hints
}
