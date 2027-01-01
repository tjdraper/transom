package protocol

// Empty is the parameters or the result of a message that has none.
type Empty struct{}

// Message is one kind of message, and the rules on who may send it.
type Message struct {
	Method       string
	Notification bool
	FromClient   bool
	LocalOnly    bool
	BeforeSignIn bool
	NeedsPerson  bool
	// NewParams and NewResult make a value to decode into. A notification has no result.
	NewParams func() any
	NewResult func() any
}

func request[Params, Result any](method string) Message {
	return Message{
		Method: method, FromClient: true,
		NewParams: func() any { return new(Params) },
		NewResult: func() any { return new(Result) },
	}
}

func notification[Params any](method string) Message {
	return Message{Method: method, Notification: true, NewParams: func() any { return new(Params) }}
}

func (m Message) local() Message        { m.LocalOnly = true; return m }
func (m Message) beforeSignIn() Message { m.BeforeSignIn = true; return m }
func (m Message) byPerson() Message     { m.NeedsPerson = true; return m }
func (m Message) fromClient() Message   { m.FromClient = true; return m }

// Messages is every message in the protocol, as §18 of the spec lists them.
var Messages = []Message{
	request[Hello, HelloResult]("hello").beforeSignIn(),
	request[Empty, Empty]("health").beforeSignIn(),
	request[SignIn, SignInResult]("auth/signIn").beforeSignIn(),
	request[Pair, PairResult]("pairing/pair").beforeSignIn(),
	request[Empty, Empty]("ping"),
	request[Empty, Status]("runner/status"),
	request[SetListeners, Empty]("runner/setListeners").byPerson(),
	request[OpenPairing, OpenPairingResult]("pairing/open").local().byPerson(),
	request[ClosePairing, Empty]("pairing/close").local(),
	request[SetPairingPassword, Empty]("pairing/setPassword").local(),
	request[Empty, DeviceList]("devices/list"),
	request[RevokeDevice, Empty]("devices/revoke"),
	request[Empty, ProjectList]("projects/list"),
	request[Path, AddProjectResult]("projects/add"),
	request[ProjectID, Empty]("projects/remove"),
	request[ProjectID, OpenProjectResult]("projects/open"),
	request[ProjectID, Empty]("projects/close"),
	request[ListFolders, ListFoldersResult]("folders/list"),
	request[Paths, Empty]("folders/unfollow"),
	request[CreateFile, Empty]("files/create"),
	request[FromTo, Empty]("files/move"),
	request[DuplicateFile, Empty]("files/duplicate"),
	request[DeleteFiles, DeleteFilesResult]("files/delete"),
	request[ReadFile, ReadFileResult]("files/read"),
	request[Path, LookResult]("files/look"),
	request[SendFile, Empty]("files/send"),
	request[PutFile, Empty]("files/put"),
	request[UndoAdding, DeleteFilesResult]("files/undoAdding"),
	request[OpenDocument, OpenDocumentResult]("document/open"),
	request[ReadDocument, ReadDocumentResult]("document/read"),
	request[DocumentID, Empty]("document/close"),
	request[UploadDocument, UploadDocumentResult]("document/upload"),
	request[EditDocument, EditDocumentResult]("document/edit"),
	request[ResolveConflicts, EditDocumentResult]("document/resolve"),
	request[DocumentVersion, EditDocumentResult]("document/revert"),
	request[SetEncoding, EditDocumentResult]("document/setEncoding"),
	request[SaveDocumentAs, Empty]("document/saveAs"),
	request[SaveDocuments, SaveDocumentsResult]("documents/save"),
	request[ListUnsaved, ListUnsavedResult]("documents/listUnsaved"),
	request[Empty, Path]("documents/makeScratch"),
	request[DeleteScratch, Empty]("documents/deleteScratch"),
	request[ChangeTogether, ChangeTogetherResult]("documents/changeTogether"),
	request[GroupID, ChangeTogetherResult]("documents/undoTogether"),
	request[SearchFiles, SearchFilesResult]("search/files"),
	request[SearchText, SearchTextResult]("search/text"),
	request[Path, CommittedText]("git/committed"),
	request[Path, EditorConfigFiles]("editorConfig/read"),
	request[AnswerQuestion, Empty]("question/answer").byPerson(),
	request[OpenRequest, OpenRequestResult]("open/request").local(),
	request[OpenRequestID, Empty]("open/take").local(),
	request[OpenRequestID, Empty]("open/close").local(),

	notification[Cancel]("cancel").fromClient(),
	notification[Closing]("connection/closing"),
	notification[PairingCompleted]("pairing/completed"),
	notification[ProjectList]("projects/changed"),
	notification[Paths]("folders/changed"),
	notification[DocumentChanged]("document/changed"),
	notification[UnsavedDocuments]("documents/unsaved"),
	notification[SearchFound]("search/found"),
	notification[ProjectID]("git/changed"),
	notification[MarkedFolders]("git/marked"),
	notification[ProjectID]("editorConfig/changed"),
	notification[Question]("question/asked"),
	notification[QuestionID]("question/closed"),
	notification[OpenRequested]("open/requested"),
	notification[OpenClosed]("open/closed"),
}

// LookUp finds a message by its method.
func LookUp(method string) (Message, bool) {
	for _, message := range Messages {
		if message.Method == method {
			return message, true
		}
	}
	return Message{}, false
}
