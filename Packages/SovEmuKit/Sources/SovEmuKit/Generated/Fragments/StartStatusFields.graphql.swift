// @generated
// This file was automatically generated and should not be edited.

@_exported import ApolloAPI
@_spi(Execution) @_spi(Unsafe) import ApolloAPI

extension SovEmuGraphQL {
  nonisolated struct StartStatusFields: SovEmuGraphQL.SelectionSet, Fragment {
    static var fragmentDefinition: StaticString {
      #"fragment StartStatusFields on StartStatus { __typename phase read total elapsedMs phaseMs error session { __typename ...SessionFields iceServers { __typename urls username credential } } }"#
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
    /// The game, once `READY`: what to connect to (`sessionOffer`), with its `iceServers`.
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
        .field("iceServers", [IceServer].self),
        .fragment(SessionFields.self),
      ] }
      static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
        StartStatusFields.Session.self,
        SessionFields.self
      ] }

      /// The ICE servers to connect to this game with (`RTCIceServer`s): the STUN servers, then
      /// the built-in relay (TURN) with this player's own credentials, which last a day, when it
      /// runs. Ask for them with each game rather than keeping older ones.
      var iceServers: [IceServer] { __data["iceServers"] }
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

      /// Session.IceServer
      ///
      /// Parent Type: `IceServer`
      nonisolated struct IceServer: SovEmuGraphQL.SelectionSet {
        let __data: DataDict
        init(_dataDict: DataDict) { __data = _dataDict }

        static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.IceServer }
        static var __selections: [ApolloAPI.Selection] { [
          .field("__typename", String.self),
          .field("urls", [String].self),
          .field("username", String?.self),
          .field("credential", String?.self),
        ] }
        static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
          StartStatusFields.Session.IceServer.self
        ] }

        var urls: [String] { __data["urls"] }
        /// For a TURN server.
        var username: String? { __data["username"] }
        var credential: String? { __data["credential"] }
      }
    }
  }

}