// @generated
// This file was automatically generated and should not be edited.

@_exported import ApolloAPI
@_spi(Execution) @_spi(Unsafe) import ApolloAPI

extension SovEmuGraphQL {
  nonisolated struct StartProgressQuery: GraphQLQuery {
    static let operationName: String = "StartProgress"
    static let operationDocument: ApolloAPI.OperationDocument = .init(
      definition: .init(
        #"query StartProgress($startId: String!, $iceServers: Boolean!) { startProgress(startId: $startId) { __typename ...StartStatusFields iceServers @include(if: $iceServers) { __typename ...IceServerFields } } }"#,
        fragments: [IceServerFields.self, SessionFields.self, StartStatusFields.self]
      ))

    public var startId: String
    public var iceServers: Bool

    public init(
      startId: String,
      iceServers: Bool
    ) {
      self.startId = startId
      self.iceServers = iceServers
    }

    @_spi(Unsafe) public var __variables: Variables? { [
      "startId": startId,
      "iceServers": iceServers
    ] }

    nonisolated struct Data: SovEmuGraphQL.SelectionSet {
      let __data: DataDict
      init(_dataDict: DataDict) { __data = _dataDict }

      static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.Query }
      static var __selections: [ApolloAPI.Selection] { [
        .field("startProgress", StartProgress.self, arguments: ["startId": .variable("startId")]),
      ] }
      static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
        StartProgressQuery.Data.self
      ] }

      /// How far the start `startId` (given to `beginSession`) has got: poll it every 250 ms
      /// until it is `READY`, with its `session`, or `FAILED`. Kept a minute after it finishes.
      var startProgress: StartProgress { __data["startProgress"] }

      /// StartProgress
      ///
      /// Parent Type: `StartStatus`
      nonisolated struct StartProgress: SovEmuGraphQL.SelectionSet {
        let __data: DataDict
        init(_dataDict: DataDict) { __data = _dataDict }

        static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.StartStatus }
        static var __selections: [ApolloAPI.Selection] { [
          .field("__typename", String.self),
          .fragment(StartStatusFields.self),
          .include(if: "iceServers", .field("iceServers", [IceServer].self)),
        ] }
        static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
          StartProgressQuery.Data.StartProgress.self,
          StartStatusFields.self
        ] }

        /// The ICE servers to connect to this game with (`RTCIceServer`s): the STUN servers, then
        /// the built-in relay (TURN) with this player's own credentials, which last a day. In
        /// `beginSession`'s answer, so a client can make its connection ready while the game loads.
        var iceServers: [IceServer]? { __data["iceServers"] }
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

        /// StartProgress.IceServer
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
            StartProgressQuery.Data.StartProgress.IceServer.self,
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