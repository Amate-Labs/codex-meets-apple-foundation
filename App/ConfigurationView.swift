import Codex
import Foundation
import SwiftUI
import Transport

struct ConfigurationView: View {
    @State private var serverURL = ""
    @State private var token = ""
    @State private var hasStoredToken = false
    @State private var statusMessage = ""
    @State private var statusIsError = false
    @State private var isBusy = false

    private let configurationStore = SharedConfigurationStore()
    private let credentialStore = KeychainCredentialStore()

    var body: some View {
        NavigationStack {
            Form {
                Section("Codex App Server") {
                    TextField("wss://your-host.example/ws", text: $serverURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .accessibilityLabel("Server address")
                }

                Section("Credential") {
                    SecureField(
                        hasStoredToken ? "Enter a new token to replace the stored one" : "Bearer token",
                        text: $token
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Server credential")

                    if hasStoredToken {
                        Label("Credential stored in Keychain", systemImage: "checkmark.shield")
                            .foregroundStyle(.secondary)
                    }

                    Button("Remove Credential", role: .destructive) {
                        removeCredential()
                    }
                    .disabled(!hasStoredToken || isBusy)
                }

                Section {
                    Button("Save Configuration") {
                        saveConfiguration()
                    }
                    .disabled(isBusy)

                    Button("Test Connection") {
                        Task { await testConnection() }
                    }
                    .disabled(isBusy)
                }

                if isBusy {
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Testing connection...")
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if !statusMessage.isEmpty {
                    Section("Status") {
                        Text(statusMessage)
                            .foregroundStyle(statusIsError ? .red : .secondary)
                            .accessibilityLabel(statusIsError ? "Error: \(statusMessage)" : statusMessage)
                    }
                }
            }
            .navigationTitle("Codex Connector")
            .onAppear(perform: loadStoredValues)
        }
    }

    private func loadStoredValues() {
        serverURL = configurationStore.loadServerURLString() ?? ""
        hasStoredToken = (try? credentialStore.loadToken())?.isEmpty == false
        if serverURL.isEmpty {
            statusMessage = "Enter the secure WebSocket URL and the server credential."
            statusIsError = false
        }
    }

    private func saveConfiguration() {
        let trimmedURL = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedURL) else {
            setStatus("The server address is not a valid URL.", isError: true)
            return
        }
        do {
            _ = try TransportSecurity.validatedWebSocketURL(url)
        } catch {
            setStatus(error.localizedDescription, isError: true)
            return
        }

        configurationStore.saveServerURLString(url.absoluteString)

        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedToken.isEmpty {
            do {
                try credentialStore.saveToken(trimmedToken)
                token = ""
                hasStoredToken = true
                setStatus("Configuration saved. The credential is stored in Keychain.", isError: false)
                return
            } catch {
                setStatus(error.localizedDescription, isError: true)
                return
            }
        }

        guard hasStoredToken else {
            setStatus("Server address saved. Add a credential to connect.", isError: true)
            return
        }
        setStatus("Server address saved.", isError: false)
    }

    private func removeCredential() {
        do {
            try credentialStore.deleteToken()
            token = ""
            hasStoredToken = false
            setStatus("Stored credential removed.", isError: false)
        } catch {
            setStatus(error.localizedDescription, isError: true)
        }
    }

    private func testConnection() async {
        guard let rawURL = configurationStore.loadServerURLString(),
              let url = URL(string: rawURL)
        else {
            setStatus("Save a server address before testing the connection.", isError: true)
            return
        }

        let storedToken: String
        do {
            guard let loaded = try credentialStore.loadToken(), !loaded.isEmpty else {
                setStatus("Save a server credential before testing the connection.", isError: true)
                return
            }
            storedToken = loaded
        } catch {
            setStatus(error.localizedDescription, isError: true)
            return
        }

        isBusy = true
        defer { isBusy = false }

        do {
            let configuration = try CodexClientConfiguration(serverURL: url, bearerToken: storedToken)
            let client = CodexClient(configuration: configuration)
            let info = try await client.testConnection()
            setStatus("Connected: \(info.userAgent)", isError: false)
        } catch {
            setStatus(error.localizedDescription, isError: true)
        }
    }

    private func setStatus(_ message: String, isError: Bool) {
        statusMessage = message
        statusIsError = isError
    }
}
