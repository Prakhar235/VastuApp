import CryptoKit
import FirebaseAuth
import FirebaseFunctions
import Foundation
import StoreKit

/// Wallet top-ups through Apple In-App Purchase (the iPhone's version of
/// Android's PlayBilling). Each pack is a consumable product "wallet_500" …
/// (see Wallet.topUps) in App Store Connect. After the App Store reports a
/// purchase, the verifyApplePurchase Cloud Function checks Apple's signed
/// transaction and credits the shared wallet; only then is the transaction
/// finished. Purchases that were paid but not yet credited (app killed, no
/// network) come back through Transaction.unfinished / updates on the next
/// start, so money is never lost.
@MainActor
final class AppStoreBilling: ObservableObject {
    static let shared = AppStoreBilling()

    /// True while a payment is being confirmed with the server.
    @Published private(set) var confirming = false
    /// Short result to show the user ("₹1,100 added to your wallet"); cleared by the view.
    @Published var message: String?

    private var updates: Task<Void, Never>?
    private var authHandle: AuthStateDidChangeListenerHandle?

    func start() {
        guard updates == nil else { return }
        // Purchases finishing outside a buy() call: Ask to Buy approvals, renewals of
        // interrupted ones, and anything paid on another device with this Apple ID.
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.finish(result, announce: true)
            }
        }
        // Finish any purchase left over from last time once someone is signed in.
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            guard user != nil else { return }
            Task { await self?.recoverUnfinished() }
        }
    }

    /// Opens Apple's payment sheet for the `amount` pack. Returns an error to
    /// show, or nil once the sheet has been handled; results arrive in `message`.
    func buy(amount: Int) async -> String? {
        guard let uid = Auth.auth().currentUser?.uid else { return "Sign in to add money." }
        let products: [Product]
        do {
            products = try await Product.products(for: [Wallet.productId(for: amount)])
        } catch {
            return "The App Store isn't available right now. Please try again."
        }
        guard let product = products.first else { return "This amount isn't available yet. Please try again later." }
        do {
            // Ties the purchase to this account; the server checks it before crediting.
            let result = try await product.purchase(options: [.appAccountToken(Self.accountToken(for: uid))])
            switch result {
            case .success(let verification):
                await finish(verification, announce: true)
            case .pending:
                message = "Payment pending. Money will be added once it completes."
            case .userCancelled:
                break
            @unknown default:
                break
            }
            return nil
        } catch {
            return "Payment didn't go through. You haven't been charged."
        }
    }

    private func recoverUnfinished() async {
        for await result in Transaction.unfinished {
            await finish(result, announce: true)
        }
    }

    /// Credits a paid purchase on the server, then finishes the transaction.
    private func finish(_ result: VerificationResult<Transaction>, announce: Bool) async {
        let transaction: Transaction
        switch result {
        case .verified(let t): transaction = t
        case .unverified(let t, _):
            // StoreKit couldn't verify it on the phone; the server would reject it too.
            await t.finish()
            return
        }
        guard transaction.productType == .consumable, transaction.productID.hasPrefix("wallet_") else {
            await transaction.finish()
            return
        }
        if transaction.revocationDate != nil {
            await transaction.finish()
            return
        }
        guard Auth.auth().currentUser != nil else { return } // credited once someone signs in
        confirming = true
        defer { confirming = false }
        do {
            let response = try await Functions.functions().httpsCallable("verifyApplePurchase")
                .call(["signedTransaction": result.jwsRepresentation])
            let data = response.data as? [String: Any]
            if let balance = data?["balance"] as? NSNumber { Wallet.shared.updateFromServer(balance: balance.intValue) }
            // Credited now or earlier: either way the App Store can forget it.
            await transaction.finish()
            if data?["credited"] as? Bool == true, announce {
                if let pack = Wallet.topUps.first(where: { Wallet.productId(for: $0.amount) == transaction.productID }) {
                    message = "\(rupees((pack.amount + pack.bonus) * transaction.purchasedQuantity)) added to your wallet"
                } else {
                    message = "Money added to your wallet"
                }
            }
        } catch {
            let code = FunctionsErrorCode(rawValue: (error as NSError).code)
            if code == .permissionDenied || code == .invalidArgument || code == .failedPrecondition {
                // Not this account's purchase, or not valid: nothing more to do with it.
                await transaction.finish()
                if announce { message = (error as NSError).localizedDescription }
            } else if announce {
                message = "Payment received. Adding it to your wallet is taking longer than usual — it will appear shortly."
            }
        }
    }

    /// The appAccountToken for `uid`: the first 16 bytes of sha256(uid) as a
    /// UUID. Same as appAccountTokenFor() in functions/billing.js.
    static func accountToken(for uid: String) -> UUID {
        let digest = Array(SHA256.hash(data: Data(uid.utf8)))
        let b = digest
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                           b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}
