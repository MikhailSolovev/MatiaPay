import SDKPayment
import UIKit
import WebKit

/// The real JCC screens: the card form of JCC's "Mobile SDK Payment"
/// (github.com/Radarpayments/ios-sdk) and the gateway's own 3-D Secure page in a web view.
@MainActor
public final class JCCGateway: JCCScreens {
    private let gateway: String
    private let returnHost: String
    // Kept while a screen is up: the SDK and the web view hold their callbacks weakly.
    private var screen: AnyObject?

    /// - Parameters:
    ///   - gateway: "https://gateway-test.jcc.com.cy/payment" (test) or "https://gateway.jcc.com.cy/payment".
    ///   - returnHost: the host of the backend's `returnUrl` of register.do, "matiapay.invalid" today.
    public init(gateway: String, returnHost: String) {
        self.gateway = gateway
        self.returnHost = returnHost
    }

    public func addCard(orderID: String) async -> JCCOutcome {
        guard screen == nil, let presenter = UIApplication.shared.topViewController else { return .cancelled }

        return await withCheckedContinuation { continuation in
            let form = CardForm { [weak self] outcome in
                self?.screen = nil
                continuation.resume(returning: outcome)
            }
            screen = form

            // The SDK wants a UINavigationController that is the top presented controller: it presents
            // its sheets on it, pushes the card screen onto it and pops that screen when it is done.
            presenter.present(form.host, animated: true) { [gateway] in
                _ = SdkPayment.initialize(sdkPaymentConfig: SDKPaymentConfig(
                    baseURL: gateway,
                    keyProviderUrl: gateway + "/se/keys.do"
                ))
                // shortcut: the SDK asks the gateway about the order on this, the main, thread;
                // move to a hosted page if the freeze of a slow network is noticed.
                SdkPayment.shared.checkoutWithBottomSheet(
                    controller: form.host,
                    checkoutConfig: CheckoutConfig(id: .mdOrder(id: orderID)),
                    callbackHandler: form
                )
            }
        }
    }

    public func passThreeDSecure(orderID: String) async -> JCCOutcome {
        // The gateway sends the payer on to their bank with the order's id alone ("simplified redirect").
        guard var bank = URLComponents(string: gateway + "/acsRedirect.do") else { return .cancelled }

        bank.queryItems = [URLQueryItem(name: "orderId", value: orderID)]

        guard let url = bank.url else { return .cancelled }

        return await openPage(url)
    }

    /// A page of the gateway in a web view, until the gateway is done with the customer or they close it.
    func openPage(_ url: URL) async -> JCCOutcome {
        guard screen == nil, let presenter = UIApplication.shared.topViewController else { return .cancelled }

        return await withCheckedContinuation { continuation in
            let page = GatewayPage(url: url, returnHost: returnHost) { [weak self] outcome in
                self?.screen = nil
                continuation.resume(returning: outcome)
            }
            screen = page
            presenter.present(UINavigationController(rootViewController: page), animated: true)
        }
    }
}

/// Tells whether the gateway is done with the customer: it sends them to the backend's
/// `returnUrl`, or to its own error page when the order is closed or unknown.
func gatewayIsDone(at url: URL, returnHost: String) -> Bool {
    url.host() == returnHost || url.lastPathComponent == "errors.html"
}

/// One opening of the SDK's card form: the screen the SDK works on, and its answer.
@MainActor
private final class CardForm: @preconcurrency ResultPaymentCallback {
    typealias T = PaymentResult

    let host: UINavigationController
    private var finish: ((JCCOutcome) -> Void)?

    init(finish: @escaping (JCCOutcome) -> Void) {
        self.finish = finish

        let waiting = UIViewController()
        waiting.view.backgroundColor = .systemBackground
        let spinner = UIActivityIndicatorView(style: .large)
        spinner.startAnimating()
        spinner.translatesAutoresizingMaskIntoConstraints = false
        waiting.view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: waiting.view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: waiting.view.centerYAnchor),
        ])

        host = UINavigationController(rootViewController: waiting)
        host.modalPresentationStyle = .fullScreen

        // The way out when the SDK never answers: it does not notice its 3-D Secure sheet being swiped away.
        waiting.navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .close,
            primaryAction: UIAction { [weak self] _ in self?.end(.finished(bankMessage: nil)) }
        )
    }

    func onResult(result: PaymentResult) {
        switch result.exception {
        case is SDKCancelledException:
            end(.cancelled)
        case let declined as SDKDeclinedException:
            end(.finished(bankMessage: declined.message))
        default:
            // isSuccess is not looked at: it is true only for a paid order, and a card-linking
            // order (VERIFY) is never paid.
            end(.finished(bankMessage: nil))
        }
    }

    private func end(_ outcome: JCCOutcome) {
        guard let finish else { return }
        self.finish = nil

        // From the presenter: this takes the SDK's own sheets down with the host.
        host.presentingViewController?.dismiss(animated: true) { finish(outcome) }
    }
}

/// A page of the gateway in a web view, closed when the gateway is done or the customer closes it.
@MainActor
private final class GatewayPage: UIViewController, WKNavigationDelegate {
    private let url: URL
    private let returnHost: String
    private var finish: ((JCCOutcome) -> Void)?

    init(url: URL, returnHost: String, finish: @escaping (JCCOutcome) -> Void) {
        self.url = url
        self.returnHost = returnHost
        self.finish = finish
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not in a storyboard") }

    override func loadView() {
        let webView = WKWebView()
        webView.navigationDelegate = self
        view = webView
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        // No swipe down: the bank's page is closed with the button, on purpose.
        isModalInPresentation = true
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .close,
            primaryAction: UIAction { [weak self] _ in self?.end(.cancelled) }
        )
        (view as? WKWebView)?.load(URLRequest(url: url))
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        // Asked before the address is loaded, so a returnUrl that leads nowhere is fine.
        guard action.targetFrame?.isMainFrame != false,
              let target = action.request.url,
              gatewayIsDone(at: target, returnHost: returnHost)
        else { return .allow }

        end(.finished(bankMessage: nil))

        return .cancel
    }

    private func end(_ outcome: JCCOutcome) {
        guard let finish else { return }
        self.finish = nil

        dismiss(animated: true) { finish(outcome) }
    }
}

private extension UIApplication {
    var topViewController: UIViewController? {
        var top = connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.rootViewController

        while let presented = top?.presentedViewController {
            top = presented
        }

        return top
    }
}
