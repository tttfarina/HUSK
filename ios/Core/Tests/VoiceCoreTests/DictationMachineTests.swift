import XCTest
@testable import VoiceCore

final class DictationMachineTests: XCTestCase {
    /// A machine already listening, with `base` in the field.
    private func listening(
        base: String = "", autoSend: Bool = false, maxLength: Int? = nil
    ) -> DictationMachine {
        var machine = DictationMachine(language: .fr, autoSend: autoSend, maxLength: maxLength)
        _ = machine.handle(.microphoneTapped(currentText: base, explanationSeen: true))
        _ = machine.handle(.permissionsGranted(onDeviceAvailable: true, serverConsentGiven: false))
        return machine
    }

    // MARK: Start

    func testFirstTapExplainsBeforeAskingPermissions() {
        var machine = DictationMachine(language: .fr)
        XCTAssertEqual(machine.handle(.microphoneTapped(currentText: "", explanationSeen: false)),
                       [.showPermissionExplanation])
        XCTAssertEqual(machine.state, .explainingPermissions)
        XCTAssertEqual(machine.handle(.explanationAccepted), [.requestPermissions])
        XCTAssertEqual(machine.state, .requestingPermissions)
    }

    func testDecliningTheExplanationGoesBackToIdle() {
        var machine = DictationMachine(language: .fr)
        _ = machine.handle(.microphoneTapped(currentText: "", explanationSeen: false))
        XCTAssertEqual(machine.handle(.explanationDeclined), [])
        XCTAssertEqual(machine.state, .idle)
    }

    func testTapAfterExplanationSeenAsksPermissionsDirectly() {
        var machine = DictationMachine(language: .en)
        XCTAssertEqual(machine.handle(.microphoneTapped(currentText: "", explanationSeen: true)), [.requestPermissions])
        XCTAssertEqual(machine.state, .requestingPermissions)
    }

    func testOnDeviceRecognitionIsRequiredWhenAvailable() {
        var machine = DictationMachine(language: .fr)
        _ = machine.handle(.microphoneTapped(currentText: "", explanationSeen: true))
        XCTAssertEqual(machine.handle(.permissionsGranted(onDeviceAvailable: true, serverConsentGiven: false)),
                       [.startRecognition(requireOnDevice: true)])
        XCTAssertEqual(machine.state, .listening)
    }

    func testServerModeNeedsItsOwnConsent() {
        var machine = DictationMachine(language: .fr)
        _ = machine.handle(.microphoneTapped(currentText: "", explanationSeen: true))
        XCTAssertEqual(machine.handle(.permissionsGranted(onDeviceAvailable: false, serverConsentGiven: false)),
                       [.askServerConsent])
        XCTAssertEqual(machine.state, .awaitingServerConsent)
        XCTAssertEqual(machine.handle(.serverConsentGiven), [.startRecognition(requireOnDevice: false)])
        XCTAssertEqual(machine.state, .listening)
    }

    func testServerModeWithConsentAlreadyGivenStartsDirectly() {
        var machine = DictationMachine(language: .fr)
        _ = machine.handle(.microphoneTapped(currentText: "", explanationSeen: true))
        XCTAssertEqual(machine.handle(.permissionsGranted(onDeviceAvailable: false, serverConsentGiven: true)),
                       [.startRecognition(requireOnDevice: false)])
    }

    func testDecliningServerConsentStopsWithoutError() {
        var machine = DictationMachine(language: .fr)
        _ = machine.handle(.microphoneTapped(currentText: "", explanationSeen: true))
        _ = machine.handle(.permissionsGranted(onDeviceAvailable: false, serverConsentGiven: false))
        XCTAssertEqual(machine.handle(.serverConsentDeclined), [])
        XCTAssertEqual(machine.state, .idle)
    }

    func testPermissionDeniedIsAFailureThenDismissed() {
        var machine = DictationMachine(language: .fr)
        _ = machine.handle(.microphoneTapped(currentText: "", explanationSeen: true))
        XCTAssertEqual(machine.handle(.permissionsDenied(.microphone)), [])
        XCTAssertEqual(machine.state, .failed(.permissionDenied(.microphone)))
        XCTAssertFalse(machine.state.isBusy)
        _ = machine.handle(.failureDismissed)
        XCTAssertEqual(machine.state, .idle)
    }

    func testCanRetryAfterAFailure() {
        var machine = DictationMachine(language: .fr)
        _ = machine.handle(.microphoneTapped(currentText: "", explanationSeen: true))
        _ = machine.handle(.permissionsDenied(.speechRecognition))
        XCTAssertEqual(machine.handle(.microphoneTapped(currentText: "", explanationSeen: true)), [.requestPermissions])
    }

    func testResultsBeforeListeningAreIgnored() {
        var machine = DictationMachine(language: .fr)
        XCTAssertEqual(machine.handle(.partialResult("bonjour")), [])
        XCTAssertEqual(machine.handle(.finalResult("bonjour")), [])
        XCTAssertEqual(machine.state, .idle)
    }

    // MARK: Listening

    func testPartialResultsUpdateTheLiveText() {
        var machine = listening()
        XCTAssertEqual(machine.handle(.partialResult("appeler  le")), [.textChanged("Appeler le")])
        XCTAssertEqual(machine.handle(.partialResult("appeler le médecin")), [.textChanged("Appeler le médecin")])
    }

    func testTranscriptIsAddedAfterTheTextAlreadyInTheField() {
        var machine = listening(base: "Acheter du pain")
        XCTAssertEqual(machine.handle(.partialResult("et du lait")), [.textChanged("Acheter du pain et du lait")])
    }

    func testSecondTapStopsThenFinalResultDelivers() {
        var machine = listening()
        _ = machine.handle(.partialResult("ranger le salon"))
        XCTAssertEqual(machine.handle(.microphoneTapped(currentText: "", explanationSeen: true)), [.stopRecognition])
        XCTAssertEqual(machine.state, .finishing)
        XCTAssertEqual(machine.handle(.finalResult("ranger le salon")),
                       [.cancelRecognition, .deliver(text: "Ranger le salon", send: false)])
        XCTAssertEqual(machine.state, .idle)
    }

    func testFinishTimeoutDeliversWhatWasHeard() {
        var machine = listening()
        _ = machine.handle(.partialResult("ranger le salon"))
        _ = machine.handle(.silenceDetected)
        XCTAssertEqual(machine.state, .finishing)
        XCTAssertEqual(machine.handle(.finishTimedOut),
                       [.cancelRecognition, .deliver(text: "Ranger le salon", send: false)])
    }

    func testFinalResultFromTheRecogniserEndsTheDictation() {
        var machine = listening()
        XCTAssertEqual(machine.handle(.finalResult("bonjour")),
                       [.cancelRecognition, .deliver(text: "Bonjour", send: false)])
        XCTAssertEqual(machine.state, .idle)
    }

    func testEmptyFinalResultKeepsThePartialText() {
        var machine = listening()
        _ = machine.handle(.partialResult("bonjour"))
        XCTAssertEqual(machine.handle(.finalResult("")),
                       [.cancelRecognition, .deliver(text: "Bonjour", send: false)])
    }

    func testNothingHeardIsANoSpeechFailureNotAnError() {
        var machine = listening()
        _ = machine.handle(.silenceDetected)
        XCTAssertEqual(machine.handle(.finishTimedOut), [.cancelRecognition])
        XCTAssertEqual(machine.state, .failed(.noSpeech))
    }

    func testSilenceDoesNothingWhenNotListening() {
        var machine = DictationMachine(language: .fr)
        XCTAssertEqual(machine.handle(.silenceDetected), [])
        XCTAssertEqual(machine.state, .idle)
    }

    // MARK: Automatic sending

    func testAutoSendSendsWhenThePersonEndsTheDictation() {
        var machine = listening(autoSend: true)
        _ = machine.handle(.partialResult("ajoute du lait"))
        _ = machine.handle(.microphoneTapped(currentText: "", explanationSeen: true))
        XCTAssertEqual(machine.handle(.finalResult("ajoute du lait")),
                       [.cancelRecognition, .deliver(text: "Ajoute du lait", send: true)])
    }

    func testAutoSendIsOffByDefault() {
        var machine = listening()
        XCTAssertEqual(machine.handle(.finalResult("ajoute du lait")),
                       [.cancelRecognition, .deliver(text: "Ajoute du lait", send: false)])
    }

    func testAutoSendNeverSendsAfterAnInterruption() {
        var machine = listening(autoSend: true)
        _ = machine.handle(.partialResult("ajoute du lait"))
        XCTAssertEqual(machine.handle(.interrupted),
                       [.cancelRecognition, .deliver(text: "Ajoute du lait", send: false)])
        XCTAssertEqual(machine.state, .idle)
    }

    func testAutoSendNeverSendsAfterAnError() {
        var machine = listening(autoSend: true)
        _ = machine.handle(.partialResult("ajoute du lait"))
        XCTAssertEqual(machine.handle(.failed(.offline)),
                       [.cancelRecognition, .deliver(text: "Ajoute du lait", send: false)])
        XCTAssertEqual(machine.state, .failed(.offline))
    }

    func testTextCutToTheLimitIsNeverSentAutomatically() {
        var machine = listening(autoSend: true, maxLength: 10)
        let effects = machine.handle(.finalResult("une phrase beaucoup trop longue"))
        XCTAssertEqual(effects, [.cancelRecognition, .deliver(text: "Une phrase", send: false)])
    }

    // MARK: Interruptions

    func testInterruptionWithNothingHeardJustStops() {
        var machine = listening()
        XCTAssertEqual(machine.handle(.interrupted), [.cancelRecognition])
        XCTAssertEqual(machine.state, .idle)
    }

    func testLeavingTheScreenStopsAndDeliversNothing() {
        var machine = listening(autoSend: true)
        _ = machine.handle(.partialResult("bonjour"))
        XCTAssertEqual(machine.handle(.screenLeft), [.cancelRecognition])
        XCTAssertEqual(machine.state, .idle)
        XCTAssertEqual(machine.transcript, "")
    }

    func testLeavingTheScreenWhileAskingPermissionsGoesIdleWithoutEffects() {
        var machine = DictationMachine(language: .fr)
        _ = machine.handle(.microphoneTapped(currentText: "", explanationSeen: true))
        XCTAssertEqual(machine.handle(.screenLeft), [])
        XCTAssertEqual(machine.state, .idle)
    }

    func testLateResultsAfterLeavingAreIgnored() {
        var machine = listening()
        _ = machine.handle(.screenLeft)
        XCTAssertEqual(machine.handle(.finalResult("bonjour")), [])
        XCTAssertEqual(machine.handle(.partialResult("bonjour")), [])
    }

    func testFailureOutsideListeningDoesNotInventAState() {
        var machine = DictationMachine(language: .fr)
        XCTAssertEqual(machine.handle(.failed(.other)), [])
        XCTAssertEqual(machine.state, .idle)
    }

    func testRecogniserUnavailableWhileStartingIsAFailure() {
        var machine = listening()
        XCTAssertEqual(machine.handle(.failed(.languageUnsupported)), [.cancelRecognition])
        XCTAssertEqual(machine.state, .failed(.languageUnsupported))
    }

    func testStateFlags() {
        XCTAssertFalse(DictationState.idle.isBusy)
        XCTAssertFalse(DictationState.failed(.noSpeech).isBusy)
        XCTAssertTrue(DictationState.listening.isBusy)
        XCTAssertTrue(DictationState.finishing.isListening)
        XCTAssertFalse(DictationState.requestingPermissions.isListening)
    }
}
