import UIKit
import UniformTypeIdentifiers

/// Receives one or more shared text items or links, stores each in the App
/// Group so the main app can pick them up on next foreground, and shows a
/// simple confirmation.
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
        let attributedTexts = items
            .compactMap { $0.attributedContentText?.string }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !providers.isEmpty else {
            store(attributedTexts)
            return
        }
        loadTexts(from: providers, index: 0, collected: [], attributedFallback: attributedTexts)
    }

    private func loadTexts(
        from providers: [NSItemProvider],
        index: Int,
        collected: [String],
        attributedFallback: [String]
    ) {
        guard index < providers.count else {
            let texts = collected.isEmpty ? attributedFallback : collected
            DispatchQueue.main.async { [weak self] in
                self?.store(texts)
            }
            return
        }
        let provider = providers[index]
        if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            loadString(from: provider, typeIdentifier: UTType.plainText.identifier) { [weak self] text in
                self?.continueLoading(
                    from: providers,
                    index: index + 1,
                    text: text,
                    collected: collected,
                    attributedFallback: attributedFallback
                )
            }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.text.identifier) {
            loadString(from: provider, typeIdentifier: UTType.text.identifier) { [weak self] text in
                self?.continueLoading(
                    from: providers,
                    index: index + 1,
                    text: text,
                    collected: collected,
                    attributedFallback: attributedFallback
                )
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
                    self?.continueLoading(
                        from: providers,
                        index: index + 1,
                        text: text,
                        collected: collected,
                        attributedFallback: attributedFallback
                    )
                }
            }
        } else {
            loadTexts(from: providers, index: index + 1, collected: collected, attributedFallback: attributedFallback)
        }
    }

    private func loadString(
        from provider: NSItemProvider,
        typeIdentifier: String,
        completion: @escaping (String?) -> Void
    ) {
        provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
            let text: String?
            if let string = item as? String {
                text = string
            } else if let attributed = item as? NSAttributedString {
                text = attributed.string
            } else if let data = item as? Data {
                text = String(data: data, encoding: .utf8)
            } else if let url = item as? URL {
                text = url.absoluteString
            } else {
                text = nil
            }
            DispatchQueue.main.async {
                completion(text)
            }
        }
    }

    private func continueLoading(
        from providers: [NSItemProvider],
        index: Int,
        text: String?,
        collected: [String],
        attributedFallback: [String]
    ) {
        var next = collected
        if let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            next.append(trimmed)
        }
        loadTexts(from: providers, index: index, collected: next, attributedFallback: attributedFallback)
    }

    private func store(_ texts: [String]) {
        let saved = texts.reduce(into: 0) { count, text in
            if SharedImportStore.save(text: text) { count += 1 }
        }
        guard saved > 0 else {
            statusLabel.text = "Could not save to Kharcha"
            detailLabel.text = "Open Kharcha and paste the alert into Add."
            doneButton.setTitle("Close", for: .normal)
            doneButton.isHidden = false
            return
        }
        if saved == 1 {
            statusLabel.text = "Saved for Kharcha"
            detailLabel.text = "Open Kharcha and the shared text will be parsed on the Add tab for you to review. Nothing was uploaded."
        } else {
            statusLabel.text = "Saved \(saved) messages for Kharcha"
            detailLabel.text = "Open Kharcha to review and log all eligible alerts together. Nothing was uploaded."
        }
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
