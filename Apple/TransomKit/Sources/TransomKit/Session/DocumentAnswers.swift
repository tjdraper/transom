extension OpenDocument {
    func answered(_ request: DocumentRequest, with envelope: Envelope) throws {
        switch request {
        case .open: try opened(envelope)
        case .upload: try uploaded(envelope)
        case let .read(piece): try read(piece, envelope)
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
        shared.text = try Change.apply(waiting.changes, to: shared.text)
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
        let changedText = try Change.apply(changes, to: shared.text)
        guard changes.isEmpty || show(.changes(changes)) else {
            isBehind = true
            return
        }
        sinceKept = sinceKept.map { Change.compose($0, changes) }
        shared.text = changedText
        shared.version = merged.version
        text = changedText
    }

    private func startReading(_ result: DocumentOpenResult) {
        let arriving = ArrivingText(version: result.version, size: result.size)
        arriving.text = result.text.text ?? ""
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
        guard show(isLoaded ? .replacement(reading.text) : .finish) else {
            self.reading = nil
            isBehind = true
            return
        }
        sinceKept = nil
        shared.documentID = followedID
        shared.text = reading.text
        shared.version = reading.version ?? 0
        text = reading.text
        self.reading = nil
        isLoaded = true
    }

    private func read(_ piece: ArrivingText, _ envelope: Envelope) throws {
        if let error = envelope.error {
            pieceRefused(piece, error)
            return
        }
        let result = try envelope.answer(as: DocumentReadResult.self)
        if result.text.isEmpty, ByteOffset(endOf: piece.text) < result.size {
            throw SessionError.emptyPiece
        }
        piece.isAsked = false
        piece.text += result.text
        piece.size = result.size
        if reading === piece {
            if !isLoaded {
                text = piece.text
                _ = show(.more(result.text))
            }
            finishReading()
        } else if unread.first === piece, piece.isWhole, let conflictID = piece.conflictID {
            unread.removeFirst()
            others[conflictID] = .text(piece.text)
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
