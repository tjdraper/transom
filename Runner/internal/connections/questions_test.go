package connections

import (
	"context"
	"strings"
	"testing"

	"github.com/tjdraper/transom/Runner/internal/protocol"
	"github.com/tjdraper/transom/Runner/internal/questions"
)

var madeUp = protocol.Question{
	Kind: "made-up", Title: "Trust this project?", Text: "Its tools can run programs.",
	Options: []protocol.Option{{OptionID: "trust", Label: "Trust"}, {OptionID: "no", Label: "Don't Trust"}},
}

type answered struct {
	option string
	err    error
}

// waits is something in the runner that needs an answer.
func waits(ctx context.Context, board *questions.Board) <-chan answered {
	came := make(chan answered, 1)
	go func() {
		option, err := board.Ask(ctx, madeUp)
		came <- answered{option: option, err: err}
	}()
	return came
}

func startAsking(t *testing.T) (runningServer, *questions.Board) {
	t.Helper()
	var board *questions.Board
	server := start(t, func(s *Server) { board = s.Questions })
	return server, board
}

func (a *asking) hearsQuestion() protocol.Question {
	a.t.Helper()
	return hear(a, "question/asked", func(protocol.Question) bool { return true })
}

func (a *asking) hearsClosed(id string) {
	a.t.Helper()
	hear(a, "question/closed", func(closed protocol.QuestionID) bool { return closed.QuestionID == id })
}

func TestAQuestionWaitsForSomeoneToConnect(t *testing.T) {
	// Arrange
	server, board := startAsking(t)
	came := waits(t.Context(), board)

	// Act
	address := server.listens(t)
	device := server.pairs(t, address).signsIn(t, address)
	question := device.hearsQuestion()
	select {
	case early := <-came:
		t.Fatalf("it was answered %+v before anyone did", early)
	default:
	}
	asked[protocol.Empty](device, "question/answer", protocol.AnswerQuestion{QuestionID: question.QuestionID, OptionID: "trust", ByPerson: true})

	// Assert
	if question.Title != madeUp.Title || len(question.Options) != 2 || string(question.About) != "{}" {
		t.Errorf("asked %+v", question)
	}
	if answer := <-came; answer.err != nil || answer.option != "trust" {
		t.Errorf("got %+v", answer)
	}
	device.hearsClosed(question.QuestionID)
	server.asking(t).hearsNothing("question/asked")
}

func TestTheFirstAnswerCounts(t *testing.T) {
	// Arrange
	server, board := startAsking(t)
	mac, ipad := server.asking(t), server.asking(t)
	came := waits(t.Context(), board)
	id := mac.hearsQuestion().QuestionID

	// Act
	asked[protocol.Empty](mac, "question/answer", protocol.AnswerQuestion{QuestionID: id, OptionID: "no", ByPerson: true})
	_, late := ask[protocol.Empty](ipad, "question/answer", protocol.AnswerQuestion{QuestionID: id, OptionID: "trust", ByPerson: true})

	// Assert
	refused(t, late, protocol.CodeAlreadyAnswered)
	if answer := <-came; answer.option != "no" {
		t.Errorf("got %+v", answer)
	}
	if ipad.hearsQuestion().QuestionID != id {
		t.Error("the two were asked different questions")
	}
	ipad.hearsClosed(id)
}

func TestOnlyAPersonAnswersAQuestion(t *testing.T) {
	// Arrange
	server, board := startAsking(t)
	came := waits(t.Context(), board)
	mac := server.asking(t)
	id := mac.hearsQuestion().QuestionID
	script := &asking{testClient: server.connect(t), next: 1}
	script.send(strings.Replace(hello, `"interactive":true`, `"interactive":false`, 1))
	script.receive()

	// Act
	_, fromScript := ask[protocol.Empty](script, "question/answer", protocol.AnswerQuestion{QuestionID: id, OptionID: "trust", ByPerson: true})
	_, unchosen := ask[protocol.Empty](mac, "question/answer", protocol.AnswerQuestion{QuestionID: id, OptionID: "trust"})
	_, unoffered := ask[protocol.Empty](mac, "question/answer", protocol.AnswerQuestion{QuestionID: id, OptionID: "always", ByPerson: true})
	_, unknown := ask[protocol.Empty](mac, "question/answer", protocol.AnswerQuestion{QuestionID: "q_3", OptionID: "trust", ByPerson: true})

	// Assert
	refused(t, fromScript, protocol.CodeNeedsPerson)
	refused(t, unchosen, protocol.CodeNeedsPerson)
	refused(t, unoffered, protocol.CodeInvalidParams)
	refused(t, unknown, protocol.CodeNotFound)
	script.hearsNothing("question/asked")
	select {
	case answer := <-came:
		t.Errorf("it was answered %+v", answer)
	default:
	}
}

func TestAStrangerIsNotAskedAndCannotAnswer(t *testing.T) {
	// Arrange
	server, board := startAsking(t)
	waits(t.Context(), board)
	id := server.asking(t).hearsQuestion().QuestionID
	stranger := visits(t, server.listens(t))

	// Act
	_, refusal := ask[protocol.Empty](stranger.asking, "question/answer", protocol.AnswerQuestion{QuestionID: id, OptionID: "trust", ByPerson: true})

	// Assert
	refused(t, refusal, protocol.CodeUnauthenticated)
	if len(stranger.notifications) > 0 {
		t.Errorf("the stranger heard %+v", stranger.notifications)
	}
}

func TestAQuestionNobodyNeedsAnsweredIsTakenBack(t *testing.T) {
	// Arrange
	server, board := startAsking(t)
	mac := server.asking(t)
	ctx, giveUp := context.WithCancel(t.Context())
	came := waits(ctx, board)
	id := mac.hearsQuestion().QuestionID

	// Act
	giveUp()
	answer := <-came
	mac.hearsClosed(id)
	_, late := ask[protocol.Empty](mac, "question/answer", protocol.AnswerQuestion{QuestionID: id, OptionID: "trust", ByPerson: true})

	// Assert
	if answer.err == nil || answer.option != "" {
		t.Errorf("got %+v", answer)
	}
	refused(t, late, protocol.CodeNotFound)
}
