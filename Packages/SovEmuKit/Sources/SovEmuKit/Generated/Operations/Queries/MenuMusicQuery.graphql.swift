// @generated
// This file was automatically generated and should not be edited.

@_exported import ApolloAPI
@_spi(Execution) @_spi(Unsafe) import ApolloAPI

extension SovEmuGraphQL {
  nonisolated struct MenuMusicQuery: GraphQLQuery {
    static let operationName: String = "MenuMusic"
    static let operationDocument: ApolloAPI.OperationDocument = .init(
      definition: .init(
        #"query MenuMusic { menuMusic { __typename id url title artist } }"#
      ))

    public init() {}

    nonisolated struct Data: SovEmuGraphQL.SelectionSet {
      let __data: DataDict
      init(_dataDict: DataDict) { __data = _dataDict }

      static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.Query }
      static var __selections: [ApolloAPI.Selection] { [
        .field("menuMusic", [MenuMusic].self),
      ] }
      static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
        MenuMusicQuery.Data.self
      ] }

      /// The music clients play in their menus, shuffled: the playlist, each track's file, title
      /// and artist; empty for none. A client plays these rather than any of its own.
      var menuMusic: [MenuMusic] { __data["menuMusic"] }

      /// MenuMusic
      ///
      /// Parent Type: `MusicTrack`
      nonisolated struct MenuMusic: SovEmuGraphQL.SelectionSet {
        let __data: DataDict
        init(_dataDict: DataDict) { __data = _dataDict }

        static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.MusicTrack }
        static var __selections: [ApolloAPI.Selection] { [
          .field("__typename", String.self),
          .field("id", String.self),
          .field("url", String.self),
          .field("title", String.self),
          .field("artist", String?.self),
        ] }
        static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
          MenuMusicQuery.Data.MenuMusic.self
        ] }

        /// Its id in URLs, from its file's name: `guitar-skanks-sovemu`, `green-hill-zone-masato-nakamura`.
        var id: String { __data["id"] }
        /// The track (MP3 or M4A): a URL signed for this user, served with range requests.
        var url: String { __data["url"] }
        /// From the file's name: "Green Hill Zone" from `Green Hill Zone(Masato Nakamura).mp3`,
        /// underscores read as spaces. Without the brackets, the name as it is: `title-theme.mp3`
        /// is "title-theme".
        var title: String { __data["title"] }
        /// From the file's name, in brackets at its end: "Masato Nakamura". Null without one.
        var artist: String? { __data["artist"] }
      }
    }
  }

}