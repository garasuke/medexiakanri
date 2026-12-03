import SwiftUI
import WebKit

struct WebHolder: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

struct ContentView: View {
    @EnvironmentObject var m: AppModel

    var body: some View {
        VStack(spacing: 0) {
            // 3つとも常に配置して重ねる(破棄しない=再読み込みなし)
            ZStack {
                ForEach(TabID.allCases) { id in
                    WebHolder(web: m.tabs[id]!.web)
                        .opacity(m.current == id ? 1 : 0)
                        .allowsHitTesting(m.current == id)
                }
            }
            .overlay {
                if let pop = m.popup {
                    VStack(spacing: 0) {
                        HStack { Text("ログイン").font(.footnote).foregroundColor(.gray); Spacer()
                            Button("閉じる") { pop.stopLoading(); m.popup = nil } }
                            .padding(8).background(Color(UIColor.secondarySystemBackground))
                        WebHolder(web: pop)
                    }.background(Color(UIColor.systemBackground))
                }
            }
            .overlay(alignment: .top) {
                if !m.toast.isEmpty {
                    Text(m.toast).font(.footnote).padding(8)
                        .background(.black.opacity(0.75)).foregroundColor(.white).cornerRadius(8).padding(.top, 8)
                        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { m.toast = "" } }
                }
            }
            Divider()
            HStack(spacing: 0) {
                ForEach(TabID.allCases) { id in
                    Button { m.current = id } label: {
                        VStack(spacing: 2) {
                            Image(systemName: id.icon)
                            Text(id.title).font(.system(size: 10))
                        }
                        .frame(maxWidth: .infinity)
                        .foregroundColor(m.current == id ? .accentColor : .gray)
                    }
                }
                Menu {
                    Button("選択を検索") { m.searchSelection(translate: false) }
                    Button("選択を翻訳") { m.searchSelection(translate: true) }
                    Button("選択をコピー") { m.copySelection() }
                    Divider()
                    Button("再読み込み") { m.tabs[m.current]!.web.reload() }
                    Button("最初のページへ") { m.tabs[m.current]!.goHome() }
                    Button("戻る") { m.tabs[m.current]!.web.goBack() }
                    Button("設定") { m.showSettings = true }
                } label: {
                    VStack(spacing: 2) { Image(systemName: "ellipsis.circle"); Text("操作").font(.system(size: 10)) }
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 6)
            .background(Color(UIColor.systemBackground))
        }
        .sheet(isPresented: $m.showSettings) { SettingsView().environmentObject(m) }
    }
}

struct SettingsView: View {
    @EnvironmentObject var m: AppModel
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationView {
            Form {
                Section("Prompt Studio(PC側のアドレス)") {
                    TextField("http://192.168.0.143:8790/", text: $m.psURL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("このアドレスで開き直す") { m.tabs[.ps]!.goHome(); dismiss() }
                }
                Section("SeaArt") {
                    TextField("https://www.seaart.ai/", text: $m.seaartURL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Section("調べ物の最初のページ") {
                    TextField("https://www.google.com/", text: $m.searchURL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Section(footer: Text("PC側で Prompt Studio を、他の端末から接続できる設定で起動してください。VPN(Tailscale等)経由の場合はそのアドレスを入れます。")) { EmptyView() }
            }
            .navigationTitle("設定")
            .toolbar { Button("閉じる") { dismiss() } }
        }
    }
}
