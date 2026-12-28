package protocol

import (
	"encoding/json"
	"os"
	"testing"
)

func TestVersionsFixture(t *testing.T) {
	data, err := os.ReadFile("../../../Protocol/fixtures/versions.json")
	if err != nil {
		t.Fatal(err)
	}
	var fixture struct {
		Current Versions `json:"current"`
		Cases   []struct {
			Name      string    `json:"name"`
			App       Versions  `json:"app"`
			Runner    Versions  `json:"runner"`
			Agreement Agreement `json:"agreement"`
		} `json:"cases"`
	}
	if err := json.Unmarshal(data, &fixture); err != nil {
		t.Fatal(err)
	}
	if Current != fixture.Current {
		t.Errorf("Current is %+v, and the fixture says %+v", Current, fixture.Current)
	}
	if len(fixture.Cases) == 0 {
		t.Fatal("the fixture has no cases")
	}
	for _, test := range fixture.Cases {
		t.Run(test.Name, func(t *testing.T) {
			if got := Agree(test.App, test.Runner); got != test.Agreement {
				t.Errorf("got %s, want %s", got, test.Agreement)
			}
		})
	}
}
