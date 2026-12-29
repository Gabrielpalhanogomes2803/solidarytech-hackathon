package main

import (
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
)

func TestValid(t *testing.T) {
	ok := Donation{NgoID: 1, Amount: 15, DonorName: strings.Repeat("ã", 100)}
	if !ok.valid() {
		t.Fatal("doação válida recusada")
	}
	for name, change := range map[string]func(*Donation){
		"valor zero":     func(d *Donation) { d.Amount = 0 },
		"valor negativo": func(d *Donation) { d.Amount = -1 },
		"valor alto":     func(d *Donation) { d.Amount = 1e8 },
		"sem ONG":        func(d *Donation) { d.NgoID = 0 },
		"sem nome":       func(d *Donation) { d.DonorName = "" },
		"nome longo":     func(d *Donation) { d.DonorName += "a" },
	} {
		d := ok
		change(&d)
		if d.valid() {
			t.Errorf("%s deveria ser recusado", name)
		}
	}
}

func TestInvalidDonationIsBadRequest(t *testing.T) {
	w := httptest.NewRecorder()
	r := httptest.NewRequest("POST", "/donations", strings.NewReader(`{"ngo_id":1,"amount":-5,"donor_name":"Teste"}`))
	(&App{}).DonationHandler(w, r)
	if w.Code != 400 {
		t.Fatalf("esperado 400, recebido %d", w.Code)
	}
}

func TestPage(t *testing.T) {
	for query, want := range map[string][2]int{
		"":                      {100, 2147483647},
		"limit=2&before_id=10":  {2, 10},
		"limit=500":             {500, 2147483647},
		"limit=0":               {},
		"limit=501":             {},
		"limit=abc":             {},
		"before_id=0":           {},
		"before_id=-1":          {},
		"before_id=99999999999": {},
	} {
		q, _ := url.ParseQuery(query)
		limit, before, err := page(q)
		if [2]int{limit, before} != want || (err != nil) != (want[0] == 0) {
			t.Errorf("%q: limit=%d before=%d err=%v", query, limit, before, err)
		}
	}
}

func TestInvalidPageIsBadRequest(t *testing.T) {
	w := httptest.NewRecorder()
	(&App{}).DonationHandler(w, httptest.NewRequest("GET", "/donations?limit=0", nil))
	if w.Code != 400 {
		t.Fatalf("esperado 400, recebido %d", w.Code)
	}
}
