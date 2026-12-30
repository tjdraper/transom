import TransomCore

extension OpenDocument {
    func answered(_ request: DocumentRequest, with envelope: Envelope) throws {
        switch request {
        case .open: try opened(envelope)
        case .upload: try uploaded(envelope)
        case let .read(text, piece): try read(piece, of: text, envelope)
        case .edit: try edited(envelope)
        case .choice: try chosen(envelope)
        case .close: isClosed = true
        }
    }

    private func opened(_ envelope: Envelope) throws {
        if let error = envelope.error {
            refuse(error)
            return
        }
        let result = try envelope.answer(as: DocumentOpenResult.self)
        followedID = result.documentID
        if !isLoaded {
            step = .follow
            startReading(result)
            takeState(result.state)
            return
        }

        let hadUnsaved = shared.state.unsaved || !shared.state.conflicts.isEmpty
        let isNew = result.documentID != shared.documentID
        let isGone = result.text == .null
        let needsBase = result.from == nil && hasUnanswered
        if missingText != nil, isGone || needsBase {
            step = .stopped
            isLost = true
            return
        }
        if isGone || (isNew && hadUnsaved) || needsBase {
            step = .upload
            upload = Upload(documentID: result.documentID, keep: isGone || (isNew && hadUnsaved))
            remember(result.state.conflicts)
            return
        }

        step = .follow
        takeState(result.state)
        guard let from = result.from else {
            startReading(result)
            return
        }
        shared.documentID = result.documentID
        shared.version = from
        try take(Merged(version: result.version, changes: result.changes))
    }

    private func uploaded(_ envelope: Envelope) throws {
        if let error = envelope.error {
            refuse(error)
            return
        }
        let result = try envelope.answer(as: DocumentUploadResult.self)
        guard let state = result.state else {
            upload?.uploadID = result.uploadID
            upload?.isAsked = false
            return
        }
        guard let upload else {
            return
        }
        shared.documentID = upload.documentID
        shared.version = result.version ?? 0
        self.upload = nil
        step = .follow
        takeState(state)
        try take(result.merged)
    }

    private func edited(_ envelope: Envelope) throws {
        if let error = envelope.error {
            refuse(error)
            return
        }
        let result = try envelope.answer(as: DocumentEditResult.self)
        guard let waiting else {
            return
        }
        if let missingText {
            self.missingText = missingText + Change.growth(waiting.changes)
        } else {
            shared.text = try shared.text.applying(waiting.changes)
            sharedHash = nil
        }
        sinceKept = sinceKept.map { Change.compose($0, waiting.changes) }
        shared.version = result.version
        self.waiting = nil
        isSent = false
        takeState(result.state)
        try take(result.merged)
    }

    private func chosen(_ envelope: Envelope) throws {
        isChoosing = false
        if let error = envelope.error {
            refusal = error
            return
        }
        let result = try envelope.answer(as: DocumentEditResult.self)
        takeState(result.state)
        try take(result.merged)
    }

    func changed(_ changed: DocumentChanged) throws {
        guard step == .follow else {
            // A conflict's other text is sent only once.
            remember(changed.state.conflicts)
            return
        }
        takeState(changed.state)
        if changed.from == changed.version {
            return
        }
        if changed.from != shared.version {
            // An unanswered edit's answer brings this. With none, the client has to ask.
            isBehind = isBehind || waiting == nil
            return
        }
        try take(Merged(version: changed.version, changes: changed.changes))
    }

    // Makes changes from elsewhere, or ignores them when there's something typed on top.
    private func take(_ merged: Merged?) throws {
        guard missingText == nil else {
            openAfresh()
            return
        }
        guard let merged else {
            isBehind = false
            return
        }
        if waiting != nil {
            return
        }
        if !typed.isEmpty || reading != nil {
            isBehind = true
            return
        }
        isBehind = false
        if merged.changes == nil, merged.version != shared.version {
            reading = ArrivingText(version: merged.version)
            return
        }
        let changes = merged.changes ?? []
        let changedText = try shared.text.applying(changes)
        guard changes.isEmpty || show(.changes(changes)) else {
            isBehind = true
            return
        }
        sinceKept = sinceKept.map { Change.compose($0, changes) }
        shared.text = changedText
        sharedHash = changes.isEmpty ? sharedHash : nil
        shared.version = merged.version
        text = changedText
    }

    // Once the runner has every edit to a text that only it has, whoever has the file open gets it whole.
    private func openAfresh() {
        if !hasUnanswered, screen != nil {
            missingText = nil
            isLoaded = false
            step = .open
        }
    }

    private func startReading(_ result: DocumentOpenResult) {
        let arriving = ArrivingText(result)
        reading = arriving
        if !isLoaded {
            text = arriving.text
            _ = show(.start(arriving.text))
        }
        finishReading()
    }

    // False when something was typed that the session hasn't been given yet, so the text on screen
    // isn't the one this was made to.
    private func show(_ arrival: TextArrival) -> Bool {
        screen?.show(arrival) ?? true
    }

    private func finishReading() {
        guard let reading, reading.isWhole else {
            return
        }
        let arrived = reading.text
        guard show(isLoaded ? .replacement(arrived) : .finish) else {
            self.reading = nil
            isBehind = true
            return
        }
        sinceKept = nil
        shared.documentID = followedID
        shared.text = arrived
        sharedHash = nil
        shared.version = reading.version ?? 0
        text = arrived
        self.reading = nil
        isLoaded = true
    }

    private func read(_ asked: transom.TextPiece, of text: ArrivingText, _ envelope: Envelope) throws {
        let isReading = reading === text
        guard isReading || unread.first === text else {
            // Something was typed since, or another piece was refused.
            return
        }
        if let error = envelope.error {
            pieceRefused(text, error)
            return
        }
        let result = try DocumentReadResult(envelope.result ?? .null)
        try text.take(result, for: asked)
        if isReading {
            if !isLoaded {
                self.text = text.text
                let end = result.offset + ByteOffset(endOf: result.text)
                _ = show(.more(self.text, arrived: result.offset ..< end))
            }
            finishReading()
        } else if text.isWhole, let conflictID = text.conflictID {
            unread.removeFirst()
            others[conflictID] = .text(text.text.string)
            fillConflicts()
        }
    }

    private func pieceRefused(_ piece: ArrivingText, _ error: RunnerError) {
        if reading === piece {
            reading = nil
            refuse(error)
        } else if unread.first === piece {
            unread.removeFirst()
        }
    }

    // Nothing typed is ever dropped for an error. Opening the document again sorts out a version or a
    // document the runner no longer has.
    private func refuse(_ error: RunnerError) {
        isSent = false
        if step == .follow, error.code == .versionGone || error.code == .notFound {
            disconnected()
            return
        }
        step = .stopped
        refusal = error
    }

    func takeState(_ state: DocumentState) {
        remember(state.conflicts)
        shared.state = state
        path = state.path
        fillConflicts()
    }

    private func remember(_ conflicts: [Conflict]) {
        for conflict in conflicts where conflict.other != .leftOut {
            others[conflict.conflictID] = conflict.other
            if conflict.other == .null {
                unread.append(ArrivingText(conflictID: conflict.conflictID))
            }
        }
    }

    private func fillConflicts() {
        for index in shared.state.conflicts.indices {
            shared.state.conflicts[index].other = others[shared.state.conflicts[index].conflictID] ?? .leftOut
        }
    }
}
