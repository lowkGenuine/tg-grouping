import UIKit
import AccountContext
import AlertComponent
import AlertInputFieldComponent
import AppBundle
import ComponentFlow
import Display
import ItemListUI
import SwiftSignalKit
import TelegramPresentationData

func chatGroupingListItem(_ entry: ChatGroupingEntry, selected: @escaping (ChatGroupingEntry) -> Void) -> ListViewItem {
    let data = entry.presentationData
    let icon = generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Folder"), color: data.theme.list.itemAccentColor)
    let detail = entry.unreadCount > 0
        ? "\(entry.unreadCount) \(data.strings.ChatGrouping_Unread)"
        : "\(entry.group.members.count) \(entry.group.members.count == 1 ? data.strings.ChatGrouping_Chat : data.strings.ChatGrouping_Chats)"
    let label = entry.group.notificationsEnabled ? detail : "\(detail) · \(data.strings.ChatGrouping_Muted)"
    return ItemListDisclosureItem(
        presentationData: ItemListPresentationData(theme: data.theme, fontSize: data.fontSize, strings: data.strings, nameDisplayOrder: data.nameDisplayOrder, dateTimeFormat: data.dateTimeFormat),
        icon: icon,
        title: entry.group.title,
        titleFont: .bold,
        label: label,
        sectionId: 0,
        style: .plain,
        disclosureStyle: entry.isExpanded && !entry.isEditing ? .none : .arrow,
        action: { selected(entry) }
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
                component: AnyComponent(AlertTitleComponent(title: currentTitle == nil ? strings.ChatGrouping_NewGroup : strings.ChatGrouping_RenameGroup))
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
