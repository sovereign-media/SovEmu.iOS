// @generated
// This file was automatically generated and should not be edited.

@_exported import ApolloAPI
@_spi(Execution) @_spi(Unsafe) import ApolloAPI

extension SovEmuGraphQL {
  nonisolated struct TestConnectionMutation: GraphQLMutation {
    static let operationName: String = "TestConnection"
    static let operationDocument: ApolloAPI.OperationDocument = .init(
      definition: .init(
        #"mutation TestConnection($sdp: String!) { testConnection(sdp: $sdp) }"#
      ))

    public var sdp: String

    public init(sdp: String) {
      self.sdp = sdp
    }

    @_spi(Unsafe) public var __variables: Variables? { ["sdp": sdp] }

    nonisolated struct Data: SovEmuGraphQL.SelectionSet {
      let __data: DataDict
      init(_dataDict: DataDict) { __data = _dataDict }

      static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.Mutation }
      static var __selections: [ApolloAPI.Selection] { [
        .field("testConnection", String.self, arguments: ["sdp": .variable("sdp")]),
      ] }
      static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
        TestConnectionMutation.Data.self
      ] }

      /// Tests this client's connection to the game streams, for any signed-in player. Give
      /// an offer (SDP) with a receive-only video track and the `control` data channel, as for a
      /// game; the answer (SDP) comes from a peer on a free game port, answered as a game is. It
      /// checks the link as a game's start does, reports it on `control` (`link`, then
      /// `test_result`), and echoes any other data channel, for about 30 seconds.
      /// `TOO_MANY_REQUESTS` when too many tests run or the player has run too many lately: the
      /// message says which, in words to show.
      var testConnection: String { __data["testConnection"] }
    }
  }

}