import Foundation
import Security
import CryptoTokenKit

enum TokenRegistration {

    private static let extensionBundleID = "br.com.certisign.InstallCertPlugin.CertTokenExtension"
    private static let tokenInstanceID = "certisign-hsm-token"
    private static let certObjectID = "cert-0"
    private static let keyObjectID = "key-0"

    static let certificateBase64 = """
    MIIDajCCAlICCQC+XvuMmLZU4DANBgkqhkiG9w0BAQsFADB3MQswCQYDVQQGEwJC\
    UjELMAkGA1UECAwCU1AxETAPBgNVBAcMCFNhb1BhdWxvMRIwEAYDVQQKDAlDZXJ0\
    aXNpZ24xEDAOBgNVBAsMB0hTTVRlc3QxIjAgBgNVBAMMGUluc3RhbGxDZXJ0UGx1\
    Z2luVGVzdENlcnQwHhcNMjYwNDA3MTg1NTI1WhcNMzYwNDA0MTg1NTI1WjB3MQsw\
    CQYDVQQGEwJCUjELMAkGA1UECAwCU1AxETAPBgNVBAcMCFNhb1BhdWxvMRIwEAYD\
    VQQKDAlDZXJ0aXNpZ24xEDAOBgNVBAsMB0hTTVRlc3QxIjAgBgNVBAMMGUluc3Rh\
    bGxDZXJ0UGx1Z2luVGVzdENlcnQwggEiMA0GCSqGSIb3DQEBAQUAA4IBDwAwggEK\
    AoIBAQCmMf/nDClD+QpXaGy/4FRmiurDApkSXF3e0M4SQQWOrBv1wTIKPZowwr8b\
    UaGiGg3uk7PepF9S/L7q8R/ACX5KxPjNj6RnDIHrzZDan2Y/4WuiDXJVE9hNQRuJ\
    vO0SDwI2idCRp7dGpQIGwcvdksGjzzmuuGcwPUqmrzTG16RyPCDe7tZqqs4oPb28\
    iiqViWhjGKpWnpLXbhOIqwVNvj+UQtKsOLcOOQZa4tRt0T3JrJJIVLWey5IDFxxT\
    irXEUTggmX03GEOKt0+3Uo11oMrQTvg2DaVtWD1BdGs5snH0RsSI8yNuzxfZp9Nu\
    ZpD6gd3V5ibXZ6A/eQ4U3qItsf//AgMBAAEwDQYJKoZIhvcNAQELBQADggEBABcY\
    HRnQL7m8OWogxe9VRcD49d+gFNhh2YzrChtXJSa08/HdJL/ApW2ZSkgghAOduUHc\
    yAFh2grc3XCBGuGNEo4l8oHpGVz9Dx6eCJVMc9nJNnLbJAOZuUArKaMNQyGsOxxK\
    YRUcjNOhLxsAyX7J434FSMZlzuOc0RnydmJibl/LkippFINJT8vV6TgRc7CZfYyL\
    elKCQeGiwtQHX/W2GWPCoUgNWuhGoPJxc2X6Wkqc/P0XpwhZULZy2/a0N14qCtN+\
    y0e9fYmA5pdzKJEVku5ATwmXcBGEeYLjW7m/ijO2A0M8kDf/6otw2F/CD0B25dZ8\
    xYefvb4SafN8f9WGdio=
    """

    enum RegistrationError: LocalizedError {
        case invalidBase64Data
        case invalidDERCertificate
        case driverNotFound
        case keychainError(OSStatus)

        var errorDescription: String? {
            switch self {
            case .invalidBase64Data:
                return "Falha ao decodificar dados base64 do certificado"
            case .invalidDERCertificate:
                return "Os dados nao representam um certificado DER valido"
            case .driverNotFound:
                return "Extension CryptoTokenKit nao encontrada"
            case .keychainError(let status):
                let message = SecCopyErrorMessageString(status, nil) as String? ?? "codigo \(status)"
                return "Erro no Keychain: \(message)"
            }
        }
    }

    static func registerIfPossible() throws {
        let cleanBase64 = certificateBase64
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: " ", with: "")

        guard let derData = Data(base64Encoded: cleanBase64) else {
            throw RegistrationError.invalidBase64Data
        }

        guard let certificate = SecCertificateCreateWithData(nil, derData as CFData) else {
            throw RegistrationError.invalidDERCertificate
        }

        let subjectSummary = SecCertificateCopySubjectSummary(certificate) as String? ?? "(desconhecido)"
        NSLog("Registrando certificado no token: %@", subjectSummary)

        ensureExtensionRegistered()

        try registerTokenConfiguration(certificate: certificate)

        NSLog("Certificado registrado com sucesso via CryptoTokenKit")
    }

    /// Registra a extensao CryptoTokenKit no sistema via pluginkit,
    /// necessario quando o app e executado fora de /Applications (ex.: via Xcode).
     private static func ensureExtensionRegistered() {
        if TKTokenDriver.Configuration.driverConfigurations[extensionBundleID] != nil {
            NSLog("Extensao ja registrada no sistema")
            return
        }

        let appURL = Bundle.main.bundleURL

        // Forca o registro do app bundle no Launch Services para que
        // o macOS descubra as extensoes embutidas
        let lsregisterPath = "/System/Library/Frameworks/CoreServices.framework" +
            "/Versions/A/Frameworks/LaunchServices.framework" +
            "/Versions/A/Support/lsregister"
        runProcess(lsregisterPath, ["-f", appURL.path])

        guard let pluginsURL = Bundle.main.builtInPlugInsURL else {
            NSLog("BuiltInPlugIns URL nao encontrada")
            return
        }

        let appexURL = pluginsURL.appendingPathComponent("CertTokenExtension.appex")
        guard FileManager.default.fileExists(atPath: appexURL.path) else {
            NSLog("CertTokenExtension.appex nao encontrada em: %@", appexURL.path)
            return
        }

        NSLog("Registrando extensao via pluginkit: %@", appexURL.path)
        runProcess("/usr/bin/pluginkit", ["-a", appexURL.path])
        runProcess("/usr/bin/pluginkit", ["-e", "use", "-i", extensionBundleID])

        Thread.sleep(forTimeInterval: 3.0)
    }

    private static func runProcess(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
            process.waitUntilExit()
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            NSLog("%@ %@ -> exit code: %d output: %@",
                  (path as NSString).lastPathComponent,
                  arguments.joined(separator: " "),
                  process.terminationStatus,
                  output)
        } catch {
            NSLog("Falha ao executar %@: %@", path, error.localizedDescription)
        }
    }
    private static func runPluginKit(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        process.arguments = arguments

        do {
            try process.run()
            process.waitUntilExit()
            NSLog("pluginkit %@ -> exit code: %d", arguments.joined(separator: " "), process.terminationStatus)
        } catch {
            NSLog("Falha ao executar pluginkit: %@", error.localizedDescription)
        }
    }

    private static func registerTokenConfiguration(certificate: SecCertificate) throws {
        var configs = TKTokenDriver.Configuration.driverConfigurations

        for attempt in 1...5 where configs[extensionBundleID] == nil {
            NSLog("Driver nao encontrado (tentativa %d/5), aguardando...", attempt)
            Thread.sleep(forTimeInterval: 3.0)
            configs = TKTokenDriver.Configuration.driverConfigurations
        }

        let availableDrivers = configs.keys.joined(separator: ", ")
        NSLog("Drivers disponiveis: %@", availableDrivers.isEmpty ? "(nenhum)" : availableDrivers)

        guard let driverConfig = configs[extensionBundleID] else {
            throw RegistrationError.driverNotFound
        }

        let tokenConfig = driverConfig.addTokenConfiguration(for: tokenInstanceID)

        guard let certItem = TKTokenKeychainCertificate(certificate: certificate, objectID: certObjectID) else {
            throw RegistrationError.invalidDERCertificate
        }
        tokenConfig.keychainItems.append(certItem)

        guard let keyItem = TKTokenKeychainKey(certificate: certificate, objectID: keyObjectID) else {
            throw RegistrationError.invalidDERCertificate
        }
        keyItem.canSign = true
        keyItem.canDecrypt = true
        keyItem.isSuitableForLogin = false
        tokenConfig.keychainItems.append(keyItem)
    }
}
