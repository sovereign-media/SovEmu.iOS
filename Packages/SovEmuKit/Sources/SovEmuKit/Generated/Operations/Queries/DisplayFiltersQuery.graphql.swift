// @generated
// This file was automatically generated and should not be edited.

@_exported import ApolloAPI
@_spi(Execution) @_spi(Unsafe) import ApolloAPI

extension SovEmuGraphQL {
  nonisolated struct DisplayFiltersQuery: GraphQLQuery {
    static let operationName: String = "DisplayFilters"
    static let operationDocument: ApolloAPI.OperationDocument = .init(
      definition: .init(
        #"query DisplayFilters { displayFilters { __typename system filter } }"#
      ))

    public init() {}

    nonisolated struct Data: SovEmuGraphQL.SelectionSet {
      let __data: DataDict
      init(_dataDict: DataDict) { __data = _dataDict }

      static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.Query }
      static var __selections: [ApolloAPI.Selection] { [
        .field("displayFilters", [DisplayFilter].self),
      ] }
      static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
        DisplayFiltersQuery.Data.self
      ] }

      /// The display filter this user chose for each system they chose one for. A system missing
      /// here is drawn `SHARP`.
      var displayFilters: [DisplayFilter] { __data["displayFilters"] }

      /// DisplayFilter
      ///
      /// Parent Type: `SystemDisplayFilter`
      nonisolated struct DisplayFilter: SovEmuGraphQL.SelectionSet {
        let __data: DataDict
        init(_dataDict: DataDict) { __data = _dataDict }

        static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.SystemDisplayFilter }
        static var __selections: [ApolloAPI.Selection] { [
          .field("__typename", String.self),
          .field("system", SovEmuGraphQL.ID.self),
          .field("filter", GraphQLEnum<SovEmuGraphQL.DisplayFilter>.self),
        ] }
        static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
          DisplayFiltersQuery.Data.DisplayFilter.self
        ] }

        var system: SovEmuGraphQL.ID { __data["system"] }
        var filter: GraphQLEnum<SovEmuGraphQL.DisplayFilter> { __data["filter"] }
      }
    }
  }

}