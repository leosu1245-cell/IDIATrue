import SafariServices

final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let request = context.inputItems.first as? NSExtensionItem
        let message = request?.userInfo?[SFExtensionMessageKey] as? BrowserReview.Object
        DispatchQueue.global(qos: .userInitiated).async {
            let result = message.map(BrowserReview.handle) ?? BrowserReview.error("request")
            let item = NSExtensionItem()
            item.userInfo = [SFExtensionMessageKey: result]
            context.completeRequest(returningItems: [item])
        }
    }
}
