// @generated
// This file was automatically generated and should not be edited.

@_exported import ApolloAPI
@_spi(Execution) @_spi(Unsafe) import ApolloAPI

extension SovEmuGraphQL {
  nonisolated struct IceServerFields: SovEmuGraphQL.SelectionSet, Fragment {
    static var fragmentDefinition: StaticString {
      #"fragment IceServerFields on IceServer { __typename urls username credential }"#
    }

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
      IceServerFields.self
    ] }

    var urls: [String] { __data["urls"] }
    /// For a TURN server.
    var username: String? { __data["username"] }
    var credential: String? { __data["credential"] }
  }

}