package main

import (
	"net/http/httptest"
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
