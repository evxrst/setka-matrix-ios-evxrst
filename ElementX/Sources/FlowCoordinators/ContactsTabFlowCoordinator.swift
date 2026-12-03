//
// Copyright 2026 Setka Matrix.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

enum ContactsTabFlowCoordinatorAction {
    case openRoom(roomID: String)
    case showSettings
}

class ContactsTabFlowCoordinator: FlowCoordinatorProtocol {
    private let navigationStackCoordinator: NavigationStackCoordinator
    private let flowParameters: CommonFlowParameters
    private var cancellables = Set<AnyCancellable>()
    private var contactsCoordinator: SetkaContactsScreenCoordinator?

    private let actionsSubject = PassthroughSubject<ContactsTabFlowCoordinatorAction, Never>()
    var actionsPublisher: AnyPublisher<ContactsTabFlowCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }

    init(navigationStackCoordinator: NavigationStackCoordinator,
         flowParameters: CommonFlowParameters) {
        self.navigationStackCoordinator = navigationStackCoordinator
        self.flowParameters = flowParameters
    }

    func start(animated: Bool = true) {
        let clientProxy = flowParameters.userSession.clientProxy
        let coordinator = SetkaContactsScreenCoordinator(setkaAPIService: SetkaAPIService(clientProxy: clientProxy),
                                                       userSession: flowParameters.userSession,
                                                       mediaProvider: flowParameters.userSession.mediaProvider)
        contactsCoordinator = coordinator
        coordinator.start()

        coordinator.actionsPublisher
            .sink { [weak self] action in
                switch action {
                case .openChat(let roomID):
                    self?.actionsSubject.send(.openRoom(roomID: roomID))
                case .showSettings:
                    self?.actionsSubject.send(.showSettings)
                case .dismiss:
                    break
                }
            }
            .store(in: &cancellables)

        navigationStackCoordinator.setRootCoordinator(coordinator, animated: animated)
    }

    func stop() { }

    func showAddContact() {
        navigationStackCoordinator.popToRoot(animated: true)
        contactsCoordinator?.send(viewAction: .showAddContact)
    }

    func syncPhonebook() {
        navigationStackCoordinator.popToRoot(animated: true)
        contactsCoordinator?.send(viewAction: .syncPhonebook)
    }

    func shareInviteLink() {
        let clientProxy = flowParameters.userSession.clientProxy
        guard let link = SetkaServer.userSharePermalink(userID: clientProxy.userID),
              var presenter = flowParameters.windowManager.mainWindow?.rootViewController else {
            return
        }
        while let presented = presenter.presentedViewController {
            presenter = presented
        }
        let text = L10n.inviteFriendsText(InfoPlistReader.main.bundleDisplayName, link.absoluteString)
        let activityViewController = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        activityViewController.popoverPresentationController?.sourceView = presenter.view
        presenter.present(activityViewController, animated: true)
    }

    func handleAppRoute(_ appRoute: AppRoute, animated: Bool) { }
    func clearRoute(animated: Bool) { }
}
