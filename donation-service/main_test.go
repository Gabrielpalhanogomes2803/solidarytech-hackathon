package main

import (
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/aws/aws-sdk-go/aws"
	"github.com/aws/aws-sdk-go/aws/credentials"
	"github.com/aws/aws-sdk-go/aws/session"
	"github.com/aws/aws-sdk-go/service/sqs"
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

// A fila recusa as duas primeiras chamadas. O evento precisa chegar na terceira.
func TestEventIsRetried(t *testing.T) {
	var calls atomic.Int32
	queue := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if calls.Add(1) < 3 {
			w.WriteHeader(http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "application/x-amz-json-1.0")
		w.Write([]byte(`{"MessageId":"1"}`))
	}))
	defer queue.Close()
	sess := session.Must(session.NewSession(&aws.Config{
		Region: aws.String("us-east-1"), Endpoint: &queue.URL, MaxRetries: aws.Int(0),
		Credentials: credentials.NewStaticCredentials("x", "x", ""), DisableComputeChecksums: aws.Bool(true),
	}))
	(&App{SqsSvc: sqs.New(sess), SqsQueueURL: queue.URL + "/1/q"}).sendNotificationEvent(Donation{ID: 7})
	if calls.Load() != 3 {
		t.Fatalf("esperadas 3 chamadas, recebidas %d", calls.Load())
	}
}

func TestWaitEvents(t *testing.T) {
	a := &App{}
	a.events.Add(1)
	if a.waitEvents(20 * time.Millisecond) {
		t.Fatal("não deveria terminar com evento pendente")
	}
	a.events.Done()
	if !a.waitEvents(time.Second) {
		t.Fatal("deveria terminar sem eventos")
	}
}
