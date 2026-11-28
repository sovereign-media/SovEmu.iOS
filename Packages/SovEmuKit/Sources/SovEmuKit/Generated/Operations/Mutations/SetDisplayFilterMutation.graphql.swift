// @generated
// This file was automatically generated and should not be edited.

@_exported import ApolloAPI
@_spi(Execution) @_spi(Unsafe) import ApolloAPI

extension SovEmuGraphQL {
  nonisolated struct SetDisplayFilterMutation: GraphQLMutation {
    static let operationName: String = "SetDisplayFilter"
    static let operationDocument: ApolloAPI.OperationDocument = .init(
      definition: .init(
        #"mutation SetDisplayFilter($system: ID!, $filter: DisplayFilter!) { setDisplayFilter(system: $system, filter: $filter) { __typename system filter } }"#
      ))

    public var system: ID
    public var filter: GraphQLEnum<DisplayFilter>

    public init(
      system: ID,
      filter: GraphQLEnum<DisplayFilter>
    ) {
      self.system = system
      self.filter = filter
    }

    @_spi(Unsafe) public var __variables: Variables? { [
      "system": system,
      "filter": filter
    ] }

    nonisolated struct Data: SovEmuGraphQL.SelectionSet {
      let __data: DataDict
      init(_dataDict: DataDict) { __data = _dataDict }

      static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.Mutation }
      static var __selections: [ApolloAPI.Selection] { [
        .field("setDisplayFilter", SetDisplayFilter.self, arguments: [
          "system": .variable("system"),
          "filter": .variable("filter")
        ]),
      ] }
      static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
        SetDisplayFilterMutation.Data.self
      ] }

      /// Chooses this user's display filter for a system, on every client they sign in to.
      /// `SHARP` is the default, so choosing it forgets the choice. `BAD_REQUEST` for a system
      /// that is not one.
      var setDisplayFilter: SetDisplayFilter { __data["setDisplayFilter"] }

      /// SetDisplayFilter
      ///
      /// Parent Type: `SystemDisplayFilter`
      nonisolated struct SetDisplayFilter: SovEmuGraphQL.SelectionSet {
        let __data: DataDict
        init(_dataDict: DataDict) { __data = _dataDict }

        static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.SystemDisplayFilter }
        static var __selections: [ApolloAPI.Selection] { [
          .field("__typename", String.self),
          .field("system", SovEmuGraphQL.ID.self),
          .field("filter", GraphQLEnum<SovEmuGraphQL.DisplayFilter>.self),
        ] }
        static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
          SetDisplayFilterMutation.Data.SetDisplayFilter.self
        ] }

        var system: SovEmuGraphQL.ID { __data["system"] }
        var filter: GraphQLEnum<SovEmuGraphQL.DisplayFilter> { __data["filter"] }
      }
    }
  }

}