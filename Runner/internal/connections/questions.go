package connections

import (
	"context"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// hearQuestions is for a connection that has just signed in. One where nobody can answer isn't asked.
func (c *connection) hearQuestions() {
	if c.isInteractive {
		c.leaveQuestions = c.server.Questions.Join(c.notify)
	}
}

func answerQuestion(_ context.Context, client *connection, asked *protocol.AnswerQuestion) (protocol.Empty, *protocol.Error) {
	return protocol.Empty{}, client.server.Questions.Answer(asked.QuestionID, asked.OptionID)
}
