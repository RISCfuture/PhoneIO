import Foundation
import PhoneIORelayKit

do {
  let configuration = try RelayConfiguration(environment: ProcessInfo.processInfo.environment)
  try await RelayService(configuration: configuration).run()
} catch let error as RelayConfigurationError {
  FileHandle.standardError.write(Data("\(error)\n".utf8))
  exit(EXIT_FAILURE)
}
