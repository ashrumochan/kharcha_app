import UIKit
import UniformTypeIdentifiers

/// Receives shared text or a link, stores it in the App Group so the main app
/// can pick it up on next foreground, and shows a simple confirmation.
final class ShareViewController: UIViewController {
    private let statusLabel = UILabel()
    private let detailLabel = UILabel()
    private let doneButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        configureUI()
        extractSharedContent()
    }

    private func configureUI() {
        statusLabel.text = "Saving to Kharcha…"
        statusLabel.font = .preferredFont(forTextStyle: .title3)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        detailLabel.text = "The text is kept on this iPhone for you to review in Kharcha."
        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.textColor = .secondaryLabel
        detailLabel.textAlignment = .center
        detailLabel.numberOfLines = 0

        doneButton.setTitle("Done", for: .normal)
        doneButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        doneButton.addTarget(self, action: #selector(finish), for: .touchUpInside)
        doneButton.isHidden = true

        let stack = UIStackView(arrangedSubviews: [statusLabel, detailLabel, doneButton])
        stack.axis = .vertical
        stack.spacing = 16
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    private func extractSharedContent() {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            showFailure()
            return
        }
        var providers: [NSItemProvider] = []
        for item in items {
            providers.append(contentsOf: item.attachments ?? [])
        }
        loadText(from: providers, index: 0)
    }

    private func loadText(from providers: [NSItemProvider], index: Int) {
        guard index < providers.count else {
            showFailure()
            return
        }
        let provider = providers[index]
        if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { [weak self] item, _ in
                let text: String?
                if let string = item as? String {
                    text = string
                } else if let data = item as? Data {
                    text = String(data: data, encoding: .utf8)
                } else if let url = item as? URL {
                    text = url.absoluteString
                } else {
                    text = nil
                }
                DispatchQueue.main.async {
                    if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self?.store(text)
                    } else {
                        self?.loadText(from: providers, index: index + 1)
                    }
                }
            }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { [weak self] item, _ in
                let text: String?
                if let url = item as? URL {
                    text = url.absoluteString
                } else if let string = item as? String {
                    text = string
                } else {
                    text = nil
                }
                DispatchQueue.main.async {
                    if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self?.store(text)
                    } else {
                        self?.loadText(from: providers, index: index + 1)
                    }
                }
            }
        } else {
            loadText(from: providers, index: index + 1)
        }
    }

    private func store(_ text: String) {
        guard SharedImportStore.save(text: text) else {
            statusLabel.text = "Could not save to Kharcha"
            detailLabel.text = "Open Kharcha and paste the alert into Add."
            doneButton.setTitle("Close", for: .normal)
            doneButton.isHidden = false
            return
        }
        statusLabel.text = "Saved for Kharcha"
        detailLabel.text = "Open Kharcha and the shared text will be parsed on the Add tab for you to review. Nothing was uploaded."
        doneButton.isHidden = false
    }

    private func showFailure() {
        statusLabel.text = "Nothing to share"
        detailLabel.text = "Share a text alert from Messages, Notes or another app to send it to Kharcha."
        doneButton.setTitle("Close", for: .normal)
        doneButton.isHidden = false
    }

    @objc private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}
