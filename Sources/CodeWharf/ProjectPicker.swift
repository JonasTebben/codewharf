import AppKit

/// Accessory view for the "which projects to add" alert: a scrollable checkbox list,
/// a select all/none toggle and the optional "create subgroups" checkbox.
final class ProjectPicker {
    let view: NSView
    let boxes: [NSButton]
    let makeGroups: NSButton?

    init(titles: [String], tooltips: [String], groupsExample: String?) {
        boxes = zip(titles, tooltips).map { title, tip in
            let b = NSButton(checkboxWithTitle: title, target: nil, action: nil)
            b.state = .on
            b.toolTip = tip
            return b
        }
        let list = NSStackView(views: boxes)
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 6
        list.edgeInsets = NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)

        let width: CGFloat = 380
        let listSize = list.fittingSize
        let height = min(listSize.height, 260)
        list.frame = NSRect(x: 0, y: 0, width: max(width - 20, listSize.width), height: listSize.height)

        let scroll = NSScrollView()
        scroll.documentView = list
        scroll.hasVerticalScroller = listSize.height > height
        scroll.borderType = .bezelBorder
        scroll.drawsBackground = false
        // Inside a stack view the scroll view has no intrinsic size and collapses to zero without these.
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: height + 4).isActive = true
        // Stack views aren't flipped, so start scrolled to the top of a long list.
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, listSize.height - height)))

        var rows: [NSView] = [scroll]
        if boxes.count > 1 {
            rows.append(ClosureButton(title: "Select All / None") { [boxes] in
                let target: NSControl.StateValue = boxes.allSatisfy { $0.state == .on } ? .off : .on
                boxes.forEach { $0.state = target }
            })
        }
        if let groupsExample {
            let b = NSButton(checkboxWithTitle: "Create subgroups from folders (e.g. \(groupsExample))", target: nil, action: nil)
            b.state = .on
            makeGroups = b
            rows.append(b)
        } else {
            makeGroups = nil
        }
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.frame.size = stack.fittingSize
        view = stack
    }

    var selected: [Int] { boxes.indices.filter { boxes[$0].state == .on } }
}

/// NSButton with a closure instead of target/action.
final class ClosureButton: NSButton {
    private var handler: () -> Void = {}

    convenience init(title: String, handler: @escaping () -> Void) {
        self.init(frame: .zero)
        self.title = title
        bezelStyle = .rounded
        controlSize = .small
        self.handler = handler
        target = self
        action = #selector(run)
    }

    @objc private func run() { handler() }
}
