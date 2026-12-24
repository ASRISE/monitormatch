import Foundation
import MonitorMatchApp

exit(MainActor.assumeIsolated { CommandLineTool.run(CommandLine.arguments) })
