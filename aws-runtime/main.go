// Lambda snapshots this server at /ready. Start Docker only after restore so
// no daemon state, job credentials or agent identity are part of the image.
package main

import (
	"encoding/json"
	"log"
	"net/http"
	"os"
	"os/exec"
	"sync"
	"time"
)

const prefix = "/aws/lambda-microvms/runtime/v1/"

type launch struct {
	Env  map[string]string
	Args []string
}

type runner struct {
	mu  sync.Mutex
	job string
}

func (r *runner) run(w http.ResponseWriter, req *http.Request) {
	var hook struct{ RunHookPayload string }
	var payload launch
	if json.NewDecoder(http.MaxBytesReader(w, req.Body, 32768)).Decode(&hook) != nil || json.Unmarshal([]byte(hook.RunHookPayload), &payload) != nil {
		w.WriteHeader(http.StatusBadRequest)
		return
	}
	job := payload.Env["BUILDKITE_AGENT_ACQUIRE_JOB"]
	if job == "" || payload.Env["BUILDKITE_AGENT_TOKEN"] == "" || len(payload.Args) == 0 || payload.Args[0] != "start" {
		w.WriteHeader(http.StatusBadRequest)
		return
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.job != "" {
		if r.job != job {
			w.WriteHeader(http.StatusConflict)
		}
		return
	}
	daemon := exec.Command("/bin/boot")
	// Child output can contain job credentials. Report only the failed stage and status.
	if err := daemon.Start(); err != nil {
		log.Printf("Docker start failed: %v", err)
		w.WriteHeader(http.StatusInternalServerError)
		return
	}
	if err := exec.Command("/bin/ready").Run(); err != nil {
		log.Printf("Docker readiness failed: %v", err)
		w.WriteHeader(http.StatusInternalServerError)
		return
	}
	agent := exec.Command("/bin/start", payload.Args...)
	agent.Env = []string{"HOME=/root", "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"}
	for key, value := range payload.Env {
		agent.Env = append(agent.Env, key+"="+value)
	}
	if err := agent.Start(); err != nil {
		log.Printf("Agent start failed: %v", err)
		w.WriteHeader(http.StatusInternalServerError)
		return
	}
	r.job = job
	go func() {
		if err := agent.Wait(); err != nil {
			log.Printf("Agent exited: %v", err)
		}
		os.Exit(agent.ProcessState.ExitCode())
	}()
}

func main() {
	var r runner
	mux := http.NewServeMux()
	mux.HandleFunc(prefix+"ready", func(w http.ResponseWriter, req *http.Request) { w.WriteHeader(http.StatusOK) })
	mux.HandleFunc(prefix+"run", r.run)
	server := &http.Server{Addr: ":8080", Handler: mux, ReadHeaderTimeout: 5 * time.Second, Protocols: new(http.Protocols)}
	server.Protocols.SetHTTP1(true)
	server.Protocols.SetUnencryptedHTTP2(true)
	log.Fatal(server.ListenAndServe())
}
