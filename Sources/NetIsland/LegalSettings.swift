import SwiftUI

/// Privacy policy link and MIT license viewer. Shown in every build (MAS
/// guideline 5.1.1(i) requires an accessible privacy policy link inside the
/// app; MIT requires the license text to ship with the binary).
struct LegalSettings: View {
    @State private var showLicense = false

    private let privacyURL = URL(string: "https://github.com/ohwald/NetIsland#privacy")!

    var body: some View {
        HStack {
            Link("Privacy Policy", destination: privacyURL)
            Button("MIT License") {
                showLicense = true
            }
        }
        .sheet(isPresented: $showLicense) {
            VStack(alignment: .leading, spacing: Space.lg) {
                Text("MIT License")
                    .font(.headline)
                Text(MitLicense.text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("OK") { showLicense = false }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(Space.xl)
            .frame(width: 540)
            .noInitialFocus()
        }
    }
}

enum MitLicense {
    static let text = """
    MIT License

    Copyright (c) 2026 ohwald

    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all
    copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
    """
}
