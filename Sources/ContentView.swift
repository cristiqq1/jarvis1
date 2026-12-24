import SwiftUI

struct ContentView: View {
    @StateObject private var jarvis = Jarvis()
    @AppStorage("apiKey") private var apiKey = ""
    @AppStorage("model") private var model = "gemini-3.5-flash-lite"
    @State private var typed = ""
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("J.A.R.V.I.S").font(.title2.bold().monospaced()).foregroundColor(.cyan)
                Spacer()
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
            }
            Button { jarvis.toggle() } label: {
                Circle()
                    .stroke(Color.cyan, lineWidth: jarvis.listening ? 10 : 3)
                    .frame(width: 150, height: 150)
                    .shadow(color: .cyan, radius: jarvis.listening ? 25 : 5)
                    .overlay(Image(systemName: jarvis.listening ? "waveform" : "mic.fill").font(.largeTitle))
            }
            .padding()
            Text(jarvis.heard).font(.footnote).foregroundColor(.gray).lineLimit(2)
            ScrollView {
                Text(jarvis.reply).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
            HStack {
                TextField("Scrie o comandă…", text: $typed)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(send)
                Button("Trimite", action: send)
            }
        }
        .padding()
        .tint(.cyan)
        .sheet(isPresented: $showSettings) {
            Form {
                SecureField("Cheie API Gemini", text: $apiKey)
                TextField("Model", text: $model)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Gata") { showSettings = false }
            }
        }
    }

    private func send() {
        guard !typed.isEmpty else { return }
        jarvis.handle(typed)
        typed = ""
    }
}
