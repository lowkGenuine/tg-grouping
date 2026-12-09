import UIKit
import AccountContext
import AlertComponent
import AlertInputFieldComponent
import ComponentFlow
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData

func chatGroupingListItem(
    _ entry: ChatGroupingEntry,
    context: AccountContext,
    location: ChatListControllerLocation,
    interaction: ChatListNodeInteraction
) -> ChatListItem {
    return ChatListItem(
        presentationData: entry.presentationData,
        context: context,
        chatListLocation: location,
        filterData: nil,
        index: entry.index,
        content: .groupReference(.init(
            groupId: .archive,
            peers: entry.previewPeers,
            message: entry.latestMessage,
            unreadCount: entry.unreadCount,
            hiddenByDefault: false,
            appearsPinned: entry.group.pinned == true,
            storyState: nil
        )),
        editing: entry.isEditing,
        hasActiveRevealControls: false,
        selected: false,
        header: nil,
        enabledContextActions: nil,
        hiddenOffset: false,
        interaction: interaction,
        chatGrouping: entry
    )
}

func chatGroupingNameAlert(
    context: AccountContext,
    updatedPresentationData: (PresentationData, Signal<PresentationData, NoError>),
    currentTitle: String?,
    apply: @escaping (String) -> Void
) -> AlertScreen {
    let strings = updatedPresentationData.0.strings
    let state = AlertInputFieldComponent.ExternalState()
    var submit: (() -> Void)?
    let controller = AlertScreen(
        configuration: AlertScreen.Configuration(allowInputInset: true),
        contentSignal: .single([
            AnyComponentWithIdentity(
                id: "title",
                component: AnyComponent(AlertTitleComponent(title: currentTitle == nil ? strings.ChatGrouping_NameTitle : strings.ChatGrouping_RenameGroup))
            ),
            AnyComponentWithIdentity(
                id: "input",
                component: AnyComponent(AlertInputFieldComponent(
                    context: context,
                    initialValue: currentTitle,
                    placeholder: strings.ChatGrouping_Name,
                    characterLimit: 32,
                    hasClearButton: true,
                    isInitiallyFocused: true,
                    externalState: state,
                    returnKeyAction: { submit?() }
                ))
            )
        ]),
        actionsSignal: .single([
            .init(title: strings.Common_Cancel, action: {}),
            .init(title: strings.Common_Done, type: .default, action: { submit?() }, autoDismiss: false)
        ]),
        updatedPresentationData: updatedPresentationData
    )
    submit = { [weak controller] in
        let title = state.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            state.animateError()
            return
        }
        controller?.dismiss()
        apply(title)
    }
    return controller
}
