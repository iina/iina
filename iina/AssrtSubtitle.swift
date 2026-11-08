//
//  AssrtSubtitle.swift
//  iina
//
//  Created by Collider LI on 26/2/2018.
//  Copyright © 2018 lhc. All rights reserved.
//

import Foundation
import Just
import PromiseKit

class Assrt {
  class Subtitle: OnlineSubtitle {
    struct File {
      var url: URL
      var filename: String
    }

    var id: Int
    var nativeName: String
    var uploadTime: String
    var subType: String

    var subLang: String?
    var title: String?
    var filename: String?
    var size: String?
    var url: URL?
    var fileList: [File]?

    init(index: Int, id: Int, nativeName: String, uploadTime: String, subType: String?, subLang: String?) {
      self.id = id
      self.nativeName = nativeName
      if self.nativeName.isEmpty {
        self.nativeName = "[No title]"
      }
      self.uploadTime = uploadTime
      if let subType = subType {
        self.subType = subType
      } else {
        self.subType = "Unknown"
      }
      self.subLang = subLang
      super.init(index: index)
    }

    override func download() -> Promise<[URL]> {
      if let fileList = fileList {
        // download from file list
        var fileGenerator = fileList.makeIterator()
        let generator = AnyIterator<Promise<URL>> {
          guard let file = fileGenerator.next() else {
            return nil
          }
          return Promise { resolver in
            Just.get(file.url, asyncCompletionHandler: { response in
              guard response.ok, let data = response.content else {
                resolver.reject(OnlineSubtitle.CommonError.networkError(response.error))
                return
              }
              let subFilename = "[\(self.index)]\(file.filename)"
              if let url = data.saveToFolder(Utility.tempDirURL, filename: subFilename) {
                resolver.fulfill(url)
              }
            })
          }
        }

        return when(fulfilled: generator, concurrently: 2)
      } else if let url = url, let filename = filename {
        // download from url
        return Promise { resolver in
          Just.get(url, asyncCompletionHandler: { response in
            guard response.ok, let data = response.content else {
              resolver.reject(OnlineSubtitle.CommonError.networkError(response.error))
              return
            }
            let subFilename = "[\(self.index)]\(filename)"
            guard let url = data.saveToFolder(Utility.tempDirURL, filename: subFilename) else {
              resolver.reject(OnlineSubtitle.CommonError.fsError)
              return
            }
            resolver.fulfill([url])
          })
        }
      } else {
        return Promise(error: OnlineSubtitle.CommonError.networkError(nil))
      }
    }

    override func getDescription() -> (name: String, left: String, right: String) {
      (
        nativeName,
        subType + " " + (subLang ?? ""),
        uploadTime
      )
    }
  }

  enum Error: Int, Swift.Error {
    case noSuchUser = 1
    case queryTooShort = 101
    case missingArg = 20000
    case invalidToken = 20001
    case endPointNotFound = 20400
    case subNotFound = 20900
    case serverError = 30000
    case databaseError = 30001
    case searchEngineError = 30002
    case tempUnavailable = 30300
    case exceedLimit = 30900

    case userCanceled = 80000
    // lower level error
    case wrongResponseFormat = 90000
    case networkError = 90001
  }

  class Fetcher: OnlineSubtitle.DefaultFetcher, OnlineSubtitleFetcher {
    typealias Subtitle = Assrt.Subtitle

    private let searchApi = "https://api.assrt.net/v1/sub/search"
    private let detailApi = "https://api.assrt.net/v1/sub/detail"

    var token: String
    var usesUserToken = false

    private let subChooseViewController = SubChooseViewController()

    required init() {
      let userToken = Preference.string(for: .assrtToken)
      if let token = userToken, token.count == 32 {
        self.token = token
        usesUserToken = true
      } else {
        self.token = "5IzWrb2J099vmA96ECQXwdRSe9xdoBUv"
      }
    }

    func fetch(from url: URL, withProviderID id: String, playerCore player: PlayerCore) -> Promise<[Subtitle]> {
      firstly { () -> Promise<[Subtitle]> in
        if !self.checkToken() {
          throw OnlineSubtitle.CommonError.canceled
        }
        return self.search(url.deletingPathExtension().lastPathComponent)
      }.then { subs in
        self.showSubSelectWindow(with: subs)
      }.thenMap { sub -> Promise<Subtitle> in
        self.loadDetails(forSub: sub)
      }
    }

    func checkToken() -> Bool {
      if usesUserToken {
        return true
      }
      // show alert for unregistered users
      let alert = NSAlert()
      alert.messageText = NSLocalizedString("alert.title_warning", comment: "Warning")
      alert.informativeText = String(format: NSLocalizedString("alert.assrt_register", comment: "alert.assrt_register"))
      alert.alertStyle = .warning
      alert.addButton(withTitle: NSLocalizedString("alert.assrt_register.register", comment: "alert.assrt_register.register"))
      alert.addButton(withTitle: NSLocalizedString("alert.assrt_register.try", comment: "alert.assrt_register.try"))
      let result = alert.runModal()
      if result == .alertFirstButtonReturn {
        // if user chose register
        NSWorkspace.shared.open(URL(string: AppData.assrtRegisterLink)!)
        var newToken = ""
        if Utility.quickPromptPanel("assrt_token_prompt", callback: { newToken = $0 }) {
          if newToken.count == 32 {
            Preference.set(newToken, for: .assrtToken)
            self.token = newToken
            return true
          } else {
            Utility.showAlert("assrt_token_invalid")
          }
        }
        return false
      }
      return true
    }

    func search(_ query: String) -> Promise<[Subtitle]> {
      return Promise { resolver in
        let params: [String: Any] = ["q": query, "is_file": 1, "no_muxer": 1]
        Just.post(searchApi, params: params, headers: header, asyncCompletionHandler: { result in
          guard let json = result.json as? [String: Any] else {
            resolver.reject(Error.networkError)
            return
          }
          guard let status = json["status"] as? Int else {
            resolver.reject(Error.wrongResponseFormat)
            return
          }
          if let error = Error(rawValue: status) {
            resolver.reject(error)
            return
          }
          // handle result
          guard let subDict = json["sub"] as? [String: Any] else {
            resolver.reject(Error.wrongResponseFormat)
            return
          }
          // assrt will return `sub: {}` when no result
          if let _ = subDict["subs"] as? [String: Any] {
            resolver.fulfill([])
            return
          }
          guard let subArray = subDict["subs"] as? [[String: Any]] else {
            resolver.reject(Error.wrongResponseFormat)
            return
          }
          var subtitles: [Subtitle] = []
          var index = 0
          for sub in subArray {
            var subLang: String? = nil
            if let lang = sub["lang"] as? [String: Any], let desc = lang["desc"] as? String {
              subLang = desc
            }
            subtitles.append(Subtitle(index: index,
                                           id: sub["id"] as! Int,
                                           nativeName: sub["native_name"] as! String,
                                           uploadTime: sub["upload_time"] as! String,
                                           subType: sub["subtype"] as? String,
                                           subLang: subLang))
            index += 1
          }
          resolver.fulfill(subtitles)
        })
      }
    }

    func showSubSelectWindow(with subs: [Subtitle]) -> Promise<[Subtitle]> {
      return Promise { resolver in
        // return when found 0 or 1 sub
        if subs.count <= 1 {
          resolver.fulfill(subs)
          return
        }
        subChooseViewController.subtitles = subs
        subChooseViewController.context = self

        subChooseViewController.userDoneAction = { subs in
          resolver.fulfill(subs as! [Subtitle])
        }
        subChooseViewController.userCanceledAction = {
          resolver.reject(OnlineSubtitle.CommonError.canceled)
        }
        PlayerCore.active.sendOSD(.foundSub(subs.count), autoHide: false, accessoryView: subChooseViewController.view)
        subChooseViewController.tableView.reloadData()
      }
    }

    func loadDetails(forSub sub: Subtitle) -> Promise<Subtitle> {
      return Promise { resolver in
        Just.post(detailApi, params: ["id": sub.id], headers: header, asyncCompletionHandler: { result in
          guard let json = result.jsonIgnoringError as? [String: Any] else {
            resolver.reject(Error.networkError)
            return
          }
          guard let status = json["status"] as? Int else {
            resolver.reject(Error.wrongResponseFormat)
            return
          }
          if let error = Error(rawValue: status) {
            resolver.reject(error)
            return
          }
          guard let subDict = json["sub"] as? [String: Any] else {
            resolver.reject(Error.wrongResponseFormat)
            return
          }
          guard let subArray = subDict["subs"] as? [[String: Any]], subArray.count == 1 else {
            resolver.reject(Error.wrongResponseFormat)
            return
          }

          sub.url = Fetcher.httpsURL(subArray[0]["url"] as? String)
          sub.filename = subArray[0]["filename"] as? String

          if let fileList = subArray[0]["filelist"] as? [[String: String]] {
            // compactMap + guard: a malformed filelist entry is skipped rather than trapping
            // the previous `info["url"]!` / `URL(string:)!` force-unwraps.
            sub.fileList = fileList.compactMap { info in
              guard let url = Fetcher.httpsURL(info["url"]), let filename = info["f"] else { return nil }
              return Subtitle.File(url: url, filename: filename)
            }
          }

          resolver.fulfill(sub)
        })
      }
    }

    /// Upgrade an assrt-provided download URL to HTTPS. assrt serves subtitle files over TLS,
    /// and IINA no longer carries a cleartext ATS exception for assrt.net, so an `http://` URL
    /// in the API response must be upgraded rather than loaded insecurely (otherwise a MITM
    /// could swap in a malicious .ass/.srt fed straight into libass/ffmpeg).
    static func httpsURL(_ string: String?) -> URL? {
      guard var string = string else { return nil }
      if string.hasPrefix("http://") {
        string = "https://" + string.dropFirst("http://".count)
      }
      return URL(string: string)
    }

    private var header: [String: String] {
      return ["Authorization": "Bearer \(token)"]
    }
  }
}

extension Logger.Sub {
  static let assrt = Logger.makeSubsystem("assrt")
}
