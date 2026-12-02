// @generated
// This file was automatically generated and should not be edited.

@_exported import ApolloAPI
@_spi(Execution) @_spi(Unsafe) import ApolloAPI

extension SovEmuGraphQL {
  nonisolated struct BeginSessionMutation: GraphQLMutation {
    static let operationName: String = "BeginSession"
    static let operationDocument: ApolloAPI.OperationDocument = .init(
      definition: .init(
        #"mutation BeginSession($gameId: Int!, $startId: String!, $slot: Int) { beginSession(gameId: $gameId, startId: $startId, slot: $slot) { __typename ...StartStatusFields iceServers { __typename ...IceServerFields } } }"#,
        fragments: [IceServerFields.self, SessionFields.self, StartStatusFields.self]
      ))

    public var gameId: Int32
    public var startId: String
    public var slot: GraphQLNullable<Int32>

    public init(
      gameId: Int32,
      startId: String,
      slot: GraphQLNullable<Int32>
    ) {
      self.gameId = gameId
      self.startId = startId
      self.slot = slot
    }

    @_spi(Unsafe) public var __variables: Variables? { [
      "gameId": gameId,
      "startId": startId,
      "slot": slot
    ] }

    nonisolated struct Data: SovEmuGraphQL.SelectionSet {
      let __data: DataDict
      init(_dataDict: DataDict) { __data = _dataDict }

      static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.Mutation }
      static var __selections: [ApolloAPI.Selection] { [
        .field("beginSession", BeginSession.self, arguments: [
          "gameId": .variable("gameId"),
          "startId": .variable("startId"),
          "slot": .variable("slot")
        ]),
      ] }
      static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
        BeginSessionMutation.Data.self
      ] }

      /// Starts a game (ending this user's running one first, saved) and answers at once: follow
      /// it with `startProgress(startId)` until it is ready (`docs/GAMEPLAY.md`). `startId` is the
      /// client's own, 8–64 letters, digits, `-` or `_`. Give a `slot` to continue from that save
      /// state: it is loaded before the start is reported ready. A state that cannot be loaded is
      /// logged and the game starts afresh.
      var beginSession: BeginSession { __data["beginSession"] }

      /// BeginSession
      ///
      /// Parent Type: `StartStatus`
      nonisolated struct BeginSession: SovEmuGraphQL.SelectionSet {
        let __data: DataDict
        init(_dataDict: DataDict) { __data = _dataDict }

        static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.StartStatus }
        static var __selections: [ApolloAPI.Selection] { [
          .field("__typename", String.self),
          .field("iceServers", [IceServer].self),
          .fragment(StartStatusFields.self),
        ] }
        static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
          BeginSessionMutation.Data.BeginSession.self,
          StartStatusFields.self
        ] }

        /// The ICE servers to connect to this game with (`RTCIceServer`s): the STUN servers, then
        /// the built-in relay (TURN) with this player's own credentials, which last a day. In
        /// `beginSession`'s answer, so a client can make its connection ready while the game loads.
        var iceServers: [IceServer] { __data["iceServers"] }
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

        struct Fragments: FragmentContainer {
          let __data: DataDict
          init(_dataDict: DataDict) { __data = _dataDict }

          var startStatusFields: StartStatusFields { _toFragment() }
        }

        /// BeginSession.IceServer
        ///
        /// Parent Type: `IceServer`
        nonisolated struct IceServer: SovEmuGraphQL.SelectionSet {
          let __data: DataDict
          init(_dataDict: DataDict) { __data = _dataDict }

          static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.IceServer }
          static var __selections: [ApolloAPI.Selection] { [
            .field("__typename", String.self),
            .fragment(IceServerFields.self),
          ] }
          static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
            BeginSessionMutation.Data.BeginSession.IceServer.self,
            IceServerFields.self
          ] }

          var urls: [String] { __data["urls"] }
          /// For a TURN server.
          var username: String? { __data["username"] }
          var credential: String? { __data["credential"] }

          struct Fragments: FragmentContainer {
            let __data: DataDict
            init(_dataDict: DataDict) { __data = _dataDict }

            var iceServerFields: IceServerFields { _toFragment() }
          }
        }

        typealias Session = StartStatusFields.Session
      }
    }
  }

}