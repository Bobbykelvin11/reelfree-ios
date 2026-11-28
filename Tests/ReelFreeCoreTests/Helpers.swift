import Foundation
import XCTest
@testable import ReelFreeCore

func fixture(_ name: String) -> Data {
    guard let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"),
          let d = try? Data(contentsOf: url) else { fatalError("missing fixture \(name)") }
    return d
}
