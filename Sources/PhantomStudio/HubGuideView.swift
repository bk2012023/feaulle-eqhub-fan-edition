import SwiftUI

struct HubGuideView: View {
    @Environment(\.colorScheme) private var scheme
    private var palette: ConsolePalette { ConsolePalette(scheme: scheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("软件说明")
                        .font(.system(size: 30, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    ClientVersionLabel()
                    Text("\(PhantomApp.displayName) 是独立开发的非官方 macOS 客户端。预设库收录绯乐官方精调与社区作者分享的作品。")
                        .font(.callout)
                        .foregroundStyle(palette.subtle)
                }

                section("浏览与收藏", symbol: "star",
                        text: "在右上角选择设备型号，点卡片选中一套 EQ。点「曲线与参数」查看详细曲线、各频段的设置和作者说明。点卡片上的星标收藏，再用「只看收藏」筛选。")

                section("保存自己的调音", symbol: "slider.horizontal.3",
                        text: "点「微调副本」调整参数和作者说明，保存后可在「我的调音」继续编辑。本机副本独立保存。要从绯乐账号中永久删除自己的配置，右键点按「官网配置」卡片，选择「删除官网配置」并确认。")

                section("应用到设备", symbol: "headphones",
                        text: "连接与预设型号匹配的 USB 耳机，点「应用到耳机」，核对预设名称并确认。收到耳机回执后，按钮会显示「已应用到耳机」，列表标题右侧会亮起绿点并显示预设名称。浏览幻 MAGIC 的预设时，可点「前往官网调音」打开解码器编辑器。")

                section("同步资料库", symbol: "arrow.triangle.2.circlepath",
                        text: "在「设置 → 官网同步」点「立即同步」，登录后会保存支持耳机的免费公开预设。以后同步只补齐缺失或有变化的写入文件。已保存的预设可通过 USB 离线应用，本机调音和官网个人配置首次编码时需联网登录并连接对应耳机，已准备的版本可离线应用。自动同步可选 1 小时、6 小时或 1 天，在应用运行期间生效。")
            }
            .textSelection(.enabled)
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.horizontal, 36)
            .padding(.vertical, 26)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(palette.text)
        .background(palette.page)
    }

    private func section(_ title: String, symbol: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .foregroundStyle(palette.subtle)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(text)
                    .font(.body)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
