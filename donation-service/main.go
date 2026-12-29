package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"fmt"
	"log"
	"math"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"strconv"
	"sync"
	"syscall"
	"time"
	"unicode/utf8"

	"github.com/aws/aws-sdk-go/aws"
	"github.com/aws/aws-sdk-go/aws/session"
	"github.com/aws/aws-sdk-go/service/sqs"
	_ "github.com/jackc/pgx/v5/stdlib"
	"github.com/joho/godotenv"
)

type Donation struct {
	ID        int       `json:"id"`
	NgoID     int       `json:"ngo_id"`
	Amount    float64   `json:"amount"`
	DonorName string    `json:"donor_name"`
	Status    string    `json:"status"`
	CreatedAt time.Time `json:"created_at"`
}

// Limites das colunas da tabela donations. Fora deles o banco recusaria com erro 500.
func (d Donation) valid() bool {
	name := utf8.RuneCountInString(d.DonorName)
	return d.NgoID > 0 && d.NgoID <= math.MaxInt32 && d.Amount >= 0.01 && d.Amount < 99999999.99 && name > 0 && name <= 100
}

const (
	defaultLimit = 100
	maxLimit     = 500
)

// page lê limit e before_id. Sem before_id, começa pela doação mais recente.
func page(q url.Values) (limit, before int, err error) {
	limit, before = defaultLimit, math.MaxInt32
	if v := q.Get("limit"); v != "" {
		if limit, err = strconv.Atoi(v); err != nil || limit < 1 || limit > maxLimit {
			return 0, 0, fmt.Errorf("limit deve estar entre 1 e %d", maxLimit)
		}
	}
	if v := q.Get("before_id"); v != "" {
		if before, err = strconv.Atoi(v); err != nil || before < 1 || before > math.MaxInt32 {
			return 0, 0, fmt.Errorf("before_id deve ser um identificador positivo")
		}
	}
	return limit, before, nil
}

type App struct {
	DB          *sql.DB
	SqsSvc      *sqs.SQS
	SqsQueueURL string
	events      sync.WaitGroup
}

func main() {
	_ = godotenv.Load()

	port := os.Getenv("PORT")
	if port == "" {
		port = "8082"
	}

	dbURL := os.Getenv("DATABASE_URL")
	if dbURL == "" {
		log.Fatal("DATABASE_URL é obrigatória")
	}

	db, err := sql.Open("pgx", dbURL)
	if err != nil || db.Ping() != nil {
		log.Fatalf("Erro ao conectar ao banco de dados: %v", err)
	}
	// Quatro réplicas no teto do HPA somam 40 conexões e cabem no RDS micro.
	db.SetMaxOpenConns(10)
	db.SetMaxIdleConns(10)
	db.SetConnMaxLifetime(30 * time.Minute)
	log.Println("Conectado ao PostgreSQL (donation-service).")

	var sqsSvc *sqs.SQS
	queueURL := os.Getenv("AWS_SQS_URL")
	region := os.Getenv("AWS_REGION")
	if queueURL != "" && region != "" {
		sess, _ := session.NewSession(&aws.Config{Region: aws.String(region)})
		cfg := aws.NewConfig()
		if endpoint := os.Getenv("SQS_ENDPOINT"); endpoint != "" {
			cfg.WithEndpoint(endpoint)
		}
		sqsSvc = sqs.New(sess, cfg)
		log.Println("Integração com AWS SQS ativada.")
	}

	app := &App{DB: db, SqsSvc: sqsSvc, SqsQueueURL: queueURL}

	mux := http.NewServeMux()
	mux.HandleFunc("/ready", func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 1500*time.Millisecond)
		defer cancel()
		if _, err := db.ExecContext(ctx, "SELECT id FROM donations LIMIT 0"); err != nil {
			http.Error(w, "unavailable", http.StatusServiceUnavailable)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.Write([]byte(`{"status":"ready"}`))
	})
	mux.HandleFunc("/health", app.HealthHandler)
	mux.HandleFunc("/donations", app.DonationHandler)

	log.Printf("donation-service rodando na porta %s", port)
	server := &http.Server{Addr: ":" + port, Handler: mux, ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second, WriteTimeout: 15 * time.Second}
	stop, cancel := signal.NotifyContext(context.Background(), syscall.SIGTERM, os.Interrupt)
	defer cancel()
	go func() {
		if err := server.ListenAndServe(); err != http.ErrServerClosed {
			log.Fatal(err)
		}
	}()
	<-stop.Done()
	// O Kubernetes espera 30 s: 5 s do preStop, até 10 s para as requisições e 12 s para os eventos.
	ctx, done := context.WithTimeout(context.Background(), 10*time.Second)
	defer done()
	if err := server.Shutdown(ctx); err != nil {
		log.Printf("Requisições interrompidas no desligamento: %v", err)
	}
	if !app.waitEvents(12 * time.Second) {
		log.Println("Desligando com eventos pendentes.")
	}
	log.Println("Desligamento concluído.")
}

func (a *App) HealthHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(http.StatusOK)
	w.Write([]byte(`{"status":"ok","service":"donation-service"}`))
}

func (a *App) DonationHandler(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "application/json")

	if r.Method == http.MethodPost {
		var d Donation
		if err := json.NewDecoder(r.Body).Decode(&d); err != nil {
			http.Error(w, `{"error":"Payload inválido"}`, http.StatusBadRequest)
			return
		}

		if !d.valid() {
			http.Error(w, `{"error":"Dados da doação inválidos"}`, http.StatusBadRequest)
			return
		}

		d.Status = "APPROVED" // Simulação de gateway de pagamento
		err := a.DB.QueryRow(
			"INSERT INTO donations (ngo_id, amount, donor_name, status) VALUES ($1, $2, $3, $4) RETURNING id, created_at",
			d.NgoID, d.Amount, d.DonorName, d.Status,
		).Scan(&d.ID, &d.CreatedAt)

		if err != nil {
			log.Printf("Erro ao salvar doação: %v", err)
			http.Error(w, `{"error":"Erro interno"}`, http.StatusInternalServerError)
			return
		}

		if a.SqsSvc != nil {
			a.events.Add(1)
			go func() {
				defer a.events.Done()
				a.sendNotificationEvent(d)
			}()
		}

		w.WriteHeader(http.StatusCreated)
		json.NewEncoder(w).Encode(d)
		return
	}

	if r.Method == http.MethodGet {
		limit, before, err := page(r.URL.Query())
		if err != nil {
			http.Error(w, fmt.Sprintf(`{"error":%q}`, err.Error()), http.StatusBadRequest)
			return
		}
		// Busca um registro a mais para saber se existe próxima página.
		rows, err := a.DB.QueryContext(r.Context(), "SELECT id, ngo_id, amount, donor_name, status, created_at FROM donations WHERE id < $1 ORDER BY id DESC LIMIT $2", before, limit+1)
		if err != nil {
			log.Printf("Erro ao listar doações: %v", err)
			http.Error(w, `{"error":"Erro interno"}`, http.StatusInternalServerError)
			return
		}
		defer rows.Close()

		donations := []Donation{}
		for rows.Next() {
			var d Donation
			if err := rows.Scan(&d.ID, &d.NgoID, &d.Amount, &d.DonorName, &d.Status, &d.CreatedAt); err != nil {
				log.Printf("Erro ao ler doação: %v", err)
				http.Error(w, `{"error":"Erro interno"}`, http.StatusInternalServerError)
				return
			}
			donations = append(donations, d)
		}
		if err := rows.Err(); err != nil {
			log.Printf("Erro ao listar doações: %v", err)
			http.Error(w, `{"error":"Erro interno"}`, http.StatusInternalServerError)
			return
		}
		if len(donations) > limit {
			donations = donations[:limit]
			w.Header().Set("Link", fmt.Sprintf(`</donations?limit=%d&before_id=%d>; rel="next"`, limit, donations[limit-1].ID))
		}

		json.NewEncoder(w).Encode(donations)
		return
	}

	http.Error(w, `{"error":"Método não permitido"}`, http.StatusMethodNotAllowed)
}

// waitEvents informa se todos os eventos terminaram dentro do prazo.
func (a *App) waitEvents(limit time.Duration) bool {
	done := make(chan struct{})
	go func() { a.events.Wait(); close(done) }()
	select {
	case <-done:
		return true
	case <-time.After(limit):
		return false
	}
}

// Três tentativas. Se todas falharem, o log guarda o id para reenvio manual.
func (a *App) sendNotificationEvent(d Donation) {
	body, _ := json.Marshal(d)
	var err error
	for attempt := 1; attempt <= 3; attempt++ {
		ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
		_, err = a.SqsSvc.SendMessageWithContext(ctx, &sqs.SendMessageInput{
			MessageBody: aws.String(string(body)),
			QueueUrl:    aws.String(a.SqsQueueURL),
		})
		cancel()
		if err == nil {
			return
		}
		if attempt < 3 {
			time.Sleep(time.Duration(attempt) * 500 * time.Millisecond)
		}
	}
	log.Printf("EVENTO_PERDIDO doacao=%d: %v", d.ID, err)
}
