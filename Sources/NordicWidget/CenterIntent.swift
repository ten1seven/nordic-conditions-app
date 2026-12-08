import AppIntents
import NordicCore
import WidgetKit

/// The widget's one setting: which center it shows. Left empty, it follows the app's menu bar center.
struct SelectCenterIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Center"
    static let description = IntentDescription("Pick the center this widget shows.")

    @Parameter(title: "Center")
    var center: CenterEntity?

    init() {}

    static var parameterSummary: some ParameterSummary {
        Summary("Show \(\.$center)")
    }
}

/// A center the app follows, as listed in the widget's latest snapshot.
struct CenterEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Center"
    static let defaultQuery = CenterQuery()

    var id: String
    var name: String
    var location: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(location)")
    }

    init(_ entry: WidgetSnapshot.Entry) {
        id = entry.id
        name = entry.name
        location = entry.location
    }
}

struct CenterQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [CenterEntity] {
        let centers = WidgetSnapshot.load()?.centers ?? []
        return identifiers.compactMap { id in centers.first { $0.id == id }.map(CenterEntity.init) }
    }

    func suggestedEntities() async throws -> [CenterEntity] {
        (WidgetSnapshot.load()?.centers ?? []).map(CenterEntity.init)
    }
}
