// D's Musik på hjemmeskærm og låseskærm (v94). Udseende og knapper ligger i Delt/Delt.swift.
import SwiftUI
import WidgetKit

@main
struct MusikWidgets: WidgetBundle {
    var body: some Widget { NuWidget(); MixWidget(); PodWidget() }
}

struct NuWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "nu", provider: Kilde()) { e in NuFlade(e: e) }
            .configurationDisplayName("Spiller nu").description("Se, hvad der spiller, og styr det herfra.")
            .supportedFamilies([.systemSmall, .systemMedium]).contentMarginsDisabled()
    }
}
struct NuFlade: View {
    @Environment(\.widgetFamily) var f; let e: Tid
    var body: some View {
        NuView(e: e, small: f == .systemSmall).widgetURL(URL(string: "dsmusik://nu"))
            .containerBackground(for: .widget) { Vis.bund(e.s.now.flatMap { e.s.tone[$0.pic] }) }
    }
}

struct MixWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "mix", provider: Kilde()) { e in MixFlade(e: e) }
            .configurationDisplayName("Dagens mix").description("Ét tryk, så spiller dagens blanding.")
            .supportedFamilies([.systemMedium, .systemSmall, .accessoryCircular]).contentMarginsDisabled()
    }
}
struct MixFlade: View {
    @Environment(\.widgetFamily) var f; let e: Tid
    var body: some View {
        Group { if f == .accessoryCircular { LaasMix() } else { MixView(e: e, small: f == .systemSmall) } }
            .widgetURL(URL(string: "dsmusik://mix")).containerBackground(for: .widget) { Vis.bund(e.s.tone["mix"]) }
    }
}

struct PodWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "pod", provider: Kilde()) { e in PodFlade(e: e) }
            .configurationDisplayName("Podcasts").description("Fortsæt, hvor du slap, og se nye afsnit.")
            .supportedFamilies([.systemLarge, .accessoryCircular, .accessoryRectangular]).contentMarginsDisabled()
    }
}
struct PodFlade: View {
    @Environment(\.widgetFamily) var f; let e: Tid
    var body: some View {
        Group {
            if f == .accessoryCircular { LaasNye(e: e) } else if f == .accessoryRectangular { LaasPod(e: e) } else { PodView(e: e) }
        }.widgetURL(URL(string: f == .accessoryRectangular ? "dsmusik://pod" : "dsmusik://podcasts"))
            .containerBackground(for: .widget) { Vis.bund(e.s.cont.flatMap { e.s.tone[$0.pic] }) }
    }
}
