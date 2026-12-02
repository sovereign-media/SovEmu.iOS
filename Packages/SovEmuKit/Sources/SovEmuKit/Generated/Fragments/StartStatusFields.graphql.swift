// @generated
// This file was automatically generated and should not be edited.

@_exported import ApolloAPI
@_spi(Execution) @_spi(Unsafe) import ApolloAPI

extension SovEmuGraphQL {
  nonisolated struct StartStatusFields: SovEmuGraphQL.SelectionSet, Fragment {
    static var fragmentDefinition: StaticString {
      #"fragment StartStatusFields on StartStatus { __typename phase read total elapsedMs phaseMs error fraction label detail session { __typename ...SessionFields } }"#
    }

    let __data: DataDict
    init(_dataDict: DataDict) { __data = _dataDict }

    static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.StartStatus }
    static var __selections: [ApolloAPI.Selection] { [
      .field("__typename", String.self),
      .field("phase", GraphQLEnum<SovEmuGraphQL.StartPhase>.self),
      .field("read", Double?.self),
      .field("total", Double?.self),
      .field("elapsedMs", Double.self),
      .field("phaseMs", Double.self),
      .field("error", String?.self),
      .field("fraction", Double.self),
      .field("label", String.self),
      .field("detail", String.self),
      .field("session", Session?.self),
    ] }
    static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
      StartStatusFields.self
    ] }

    var phase: GraphQLEnum<SovEmuGraphQL.StartPhase> { __data["phase"] }
    /// Bytes read so far in this phase, where known.
    var read: Double? { __data["read"] }
    /// Bytes this phase will read, when known.
    var total: Double? { __data["total"] }
    /// Since the start began.
    var elapsedMs: Double { __data["elapsedMs"] }
    /// Since this phase began.
    var phaseMs: Double { __data["phaseMs"] }
    var error: String? { __data["error"] }
    /// Where the loading bar is, 0 to 1 along the whole start to the first picture
    /// (`docs/GAMEPLAY.md`, "The loading bar"); 0 once failed. A client keeps it from moving back.
    var fraction: Double { __data["fraction"] }
    /// What the bar says (`Loading the game`), and below it the megabytes read and the seconds
    /// waited, or why the start failed.
    var label: String { __data["label"] }
    var detail: String { __data["detail"] }
    /// The game, once `READY`: what to connect to (`sessionOffer`).
    var session: Session? { __data["session"] }

    /// Session
    ///
    /// Parent Type: `GameSession`
    nonisolated struct Session: SovEmuGraphQL.SelectionSet {
      let __data: DataDict
      init(_dataDict: DataDict) { __data = _dataDict }

      static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.GameSession }
      static var __selections: [ApolloAPI.Selection] { [
        .field("__typename", String.self),
        .fragment(SessionFields.self),
      ] }
      static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
        StartStatusFields.Session.self,
        SessionFields.self
      ] }

      var id: SovEmuGraphQL.ID { __data["id"] }
      var gameId: Int { __data["gameId"] }
      var system: String { __data["system"] }
      var title: String { __data["title"] }
      /// The core's name.
      var core: String { __data["core"] }
      var width: Int { __data["width"] }
      var height: Int { __data["height"] }
      var fps: Double { __data["fps"] }
      /// A client is streaming it.
      var connected: Bool { __data["connected"] }
      /// How many discs the game has (1 for most games).
      var discs: Int { __data["discs"] }
      /// The disc in the tray, from 1.
      var disc: Int { __data["disc"] }

      struct Fragments: FragmentContainer {
        let __data: DataDict
        init(_dataDict: DataDict) { __data = _dataDict }

        var sessionFields: SessionFields { _toFragment() }
      }
    }
  }

}