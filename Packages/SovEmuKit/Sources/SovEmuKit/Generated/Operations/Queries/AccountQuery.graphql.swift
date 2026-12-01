// @generated
// This file was automatically generated and should not be edited.

@_exported import ApolloAPI
@_spi(Execution) @_spi(Unsafe) import ApolloAPI

extension SovEmuGraphQL {
  nonisolated struct AccountQuery: GraphQLQuery {
    static let operationName: String = "Account"
    static let operationDocument: ApolloAPI.OperationDocument = .init(
      definition: .init(
        #"query Account { me { __typename user { __typename username role } joinedAt gamesPlayed starts lastPlayedAt saveBytes saveFiles } buildInfo { __typename version revision startedAt } }"#
      ))

    public init() {}

    nonisolated struct Data: SovEmuGraphQL.SelectionSet {
      let __data: DataDict
      init(_dataDict: DataDict) { __data = _dataDict }

      static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.Query }
      static var __selections: [ApolloAPI.Selection] { [
        .field("me", Me.self),
        .field("buildInfo", BuildInfo.self),
      ] }
      static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
        AccountQuery.Data.self
      ] }

      /// The signed-in account, with its sign-ins, what it has played and its saves: what the
      /// apps' Account screen shows.
      var me: Me { __data["me"] }
      /// Which build of the server this is, for anyone signed in (an app can show it).
      var buildInfo: BuildInfo { __data["buildInfo"] }

      /// Me
      ///
      /// Parent Type: `UserDetails`
      nonisolated struct Me: SovEmuGraphQL.SelectionSet {
        let __data: DataDict
        init(_dataDict: DataDict) { __data = _dataDict }

        static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.UserDetails }
        static var __selections: [ApolloAPI.Selection] { [
          .field("__typename", String.self),
          .field("user", User.self),
          .field("joinedAt", String?.self),
          .field("gamesPlayed", Int.self),
          .field("starts", Int.self),
          .field("lastPlayedAt", String?.self),
          .field("saveBytes", Double.self),
          .field("saveFiles", Int.self),
        ] }
        static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
          AccountQuery.Data.Me.self
        ] }

        var user: User { __data["user"] }
        /// When it was created (UTC, `YYYY-MM-DD HH:MM:SS`).
        var joinedAt: String? { __data["joinedAt"] }
        /// Different games it has started, and starts in all.
        var gamesPlayed: Int { __data["gamesPlayed"] }
        var starts: Int { __data["starts"] }
        /// Its latest game start (UTC, `YYYY-MM-DD HH:MM:SS`); null if none yet.
        var lastPlayedAt: String? { __data["lastPlayedAt"] }
        /// Its battery saves and states on disk: bytes (a Float: it can pass 2 GiB) and files.
        var saveBytes: Double { __data["saveBytes"] }
        var saveFiles: Int { __data["saveFiles"] }

        /// Me.User
        ///
        /// Parent Type: `User`
        nonisolated struct User: SovEmuGraphQL.SelectionSet {
          let __data: DataDict
          init(_dataDict: DataDict) { __data = _dataDict }

          static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.User }
          static var __selections: [ApolloAPI.Selection] { [
            .field("__typename", String.self),
            .field("username", String.self),
            .field("role", GraphQLEnum<SovEmuGraphQL.Role>.self),
          ] }
          static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
            AccountQuery.Data.Me.User.self
          ] }

          var username: String { __data["username"] }
          var role: GraphQLEnum<SovEmuGraphQL.Role> { __data["role"] }
        }
      }

      /// BuildInfo
      ///
      /// Parent Type: `BuildInfoNode`
      nonisolated struct BuildInfo: SovEmuGraphQL.SelectionSet {
        let __data: DataDict
        init(_dataDict: DataDict) { __data = _dataDict }

        static var __parentType: any ApolloAPI.ParentType { SovEmuGraphQL.Objects.BuildInfoNode }
        static var __selections: [ApolloAPI.Selection] { [
          .field("__typename", String.self),
          .field("version", String.self),
          .field("revision", String?.self),
          .field("startedAt", Double.self),
        ] }
        static var __fulfilledFragments: [any ApolloAPI.SelectionSet.Type] { [
          AccountQuery.Data.BuildInfo.self
        ] }

        /// The server's version, as the image was published: `0.1.0`, `0.1.0-rc.1` or
        /// `0.1.0-bleeding.<yyyyMMddHHmmss>`, which also names the channel. A server run from a
        /// checkout gives the crate's version.
        var version: String { __data["version"] }
        /// The commit it was built from; null for a local build.
        var revision: String? { __data["revision"] }
        /// When the server process started (Unix seconds), for its uptime.
        var startedAt: Double { __data["startedAt"] }
      }
    }
  }

}