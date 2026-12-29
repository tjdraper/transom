// Package questions holds what the runner is waiting for a person to answer (Protocol/spec.md §14).
package questions

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"log/slog"
	"slices"
	"sync"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// rememberedAtMost is how many answered questions a late answer can still be told about.
const rememberedAtMost = 100

// Board is every question that's waiting. They last only as long as whoever asked, so a runner that
// starts again has none until something asks again.
type Board struct {
	log *slog.Logger

	mu       sync.Mutex
	waiting  []*waiting
	answered []string
	people   map[*person]struct{}
}

type waiting struct {
	question protocol.Question
	answer   chan string
}

type person struct {
	notify func(method string, params any)
}

// NewBoard makes an empty board.
func NewBoard(log *slog.Logger) *Board {
	return &Board{log: log, people: map[*person]struct{}{}}
}

// Ask gives a question its ID, asks everyone who can answer, now or later, and returns the ID of the
// option someone chose. It waits however long that takes. Only the end of ctx stops it, which is
// never an answer.
func (b *Board) Ask(ctx context.Context, question protocol.Question) (string, error) {
	// An ID from before the runner started again must never fit another question.
	question.QuestionID = "q_" + rand.Text()[:16]
	if len(question.About) == 0 {
		question.About = json.RawMessage("{}")
	}
	asked := &waiting{question: question, answer: make(chan string, 1)}

	b.mu.Lock()
	b.waiting = append(b.waiting, asked)
	b.tell("question/asked", question)
	b.log.Info("asked a question", "kind", question.Kind, "clients", len(b.people))
	b.mu.Unlock()

	select {
	case option := <-asked.answer:
		return option, nil
	case <-ctx.Done():
	}
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.take(question.QuestionID) != nil {
		b.log.Info("took a question back", "kind", question.Kind)
	}
	return "", ctx.Err() //nolint:wrapcheck // It's the caller's own.
}

// Answer settles a question. The first answer counts.
func (b *Board) Answer(id, option string) *protocol.Error {
	b.mu.Lock()
	defer b.mu.Unlock()
	index := b.index(id)
	if index < 0 {
		if slices.Contains(b.answered, id) {
			return protocol.AlreadyAnswered()
		}
		return protocol.NotFound("question", "There's no such question.")
	}
	question := b.waiting[index].question
	if !slices.ContainsFunc(question.Options, func(offered protocol.Option) bool { return offered.OptionID == option }) {
		return protocol.InvalidParams()
	}
	if len(b.answered) == rememberedAtMost {
		b.answered = slices.Delete(b.answered, 0, 1)
	}
	b.answered = append(b.answered, id)
	b.take(id).answer <- option
	b.log.Info("a question was answered", "kind", question.Kind)
	return nil
}

// Join asks someone every question that's waiting, and the ones that come, until leave is called.
// notify must not wait for them.
func (b *Board) Join(notify func(method string, params any)) (leave func()) {
	joined := &person{notify: notify}
	b.mu.Lock()
	defer b.mu.Unlock()
	b.people[joined] = struct{}{}
	for _, asked := range b.waiting {
		notify("question/asked", asked.question)
	}
	return func() {
		b.mu.Lock()
		defer b.mu.Unlock()
		delete(b.people, joined)
	}
}

// take removes a question, and tells everyone that it's settled. It needs the lock.
func (b *Board) take(id string) *waiting {
	index := b.index(id)
	if index < 0 {
		return nil
	}
	taken := b.waiting[index]
	b.waiting = slices.Delete(b.waiting, index, index+1)
	b.tell("question/closed", protocol.QuestionID{QuestionID: id})
	return taken
}

// index needs the lock.
func (b *Board) index(id string) int {
	return slices.IndexFunc(b.waiting, func(asked *waiting) bool { return asked.question.QuestionID == id })
}

// tell needs the lock, so everyone hears of a question before it's closed.
func (b *Board) tell(method string, params any) {
	for person := range b.people {
		person.notify(method, params)
	}
}
