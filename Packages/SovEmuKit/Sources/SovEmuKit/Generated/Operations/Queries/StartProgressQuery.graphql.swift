// @generated
// This file was automatically generated and should not be edited.

@_exported import ApolloAPI
@_spi(Execution) @_spi(Unsafe) import ApolloAPI

extension SovEmuGraphQL {
  nonisolated struct StartProgressQuery: GraphQLQuery {
    static let operationName: String = "StartProgress"
    static let operationDocument: ApolloAPI.OperationDocument = .init(
      definition: .init(
        #"query StartProgress($startId: String!) { startProgress(startId: $startId) { __typename ...StartStatusFields } }"#,
        fragments: [SessionFields.self, StartStatusFields.self]
      ))

    public var startId: String

    public init(startId: String) {
      self.startId = startId
    }

    @_spi(Unsafe) public var __variables: Variables? { ["startId": startId] }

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
        ] }
        static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
          StartProgressQuery.Data.StartProgress.self,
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

        struct Fragments: FragmentContainer {
          let __data: DataDict
          init(_dataDict: DataDict) { __data = _dataDict }

          var startStatusFields: StartStatusFields { _toFragment() }
        }

        typealias Session = StartStatusFields.Session
      }
    }
  }

}