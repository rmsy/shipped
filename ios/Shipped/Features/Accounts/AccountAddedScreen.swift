// AccountAddedScreen.swift
import SharedKit
import SwiftUI

/// The page after adding an account, from the "Account added" board: on
/// orange, its username and that its commits count, then Done back to the
/// list.
struct AccountAddedScreen: View {
    let login: String
    /// The accounts linked now, this one included.
    let linked: Int
    let done: () -> Void

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    AccountsText.gitHub
                        .shippedFont(.eyebrow)
                        .foregroundStyle(.onBrandSecondary)
                    Spacer(minLength: Spacing.xl)
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        AccountsText.added(AccountsText.unbroken(login))
                            .shippedFont(.headline)
                            .accessibilityLabel(AccountsText.added(login))
                            .accessibilityAddTraits(.isHeader)
                        AccountsText.addedMessage(accounts: linked)
                            .shippedFont(.lede)
                    }
                    .foregroundStyle(.onBrand)
                    .fixedSize(horizontal: false, vertical: true)
                    Button(action: done) {
                        AccountsText.done
                    }
                    .buttonStyle(.shippedOnBrand)
                    .padding(.top, Spacing.xl)
                    .accessibilityIdentifier("accounts.added.done")
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(.brand)
        // The status bar dark on the orange, as on onboarding's orange
        // steps, with the system's appearance kept inside.
        .onboardingStatusBar(for: .brand)
        .testMarker("accounts.added")
    }
}

#if DEBUG
#Preview { AccountAddedScreen(login: "mona-oss", linked: 2) {} }
#endif
