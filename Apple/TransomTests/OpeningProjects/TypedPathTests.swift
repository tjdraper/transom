import Testing
@testable import Transom

struct TypedPathTests {
    @Test(arguments: [
        ("", "", ""), ("~", "~/", ""), ("~/pro", "~/", "pro"), ("/home/sam/", "/home/sam/", ""), ("/", "/", ""),
        ("shop", "", "shop"),
    ])
    func aPathIsAFolderAndTheStartOfAName(_ typed: String, _ folder: String, _ name: String) {
        #expect(TypedPath(typed).folder == folder)
        #expect(TypedPath(typed).name == name)
    }

    @Test func lettersAreFoundInOrderThoughApart() {
        let names = ["test-two.php", "TestCase.php", "index.html", "notes.txt"]
        #expect(TypedPath("~/tphp").suggestions(from: names) == ["test-two.php", "TestCase.php"])
        #expect(TypedPath("~/tc").suggestions(from: names) == ["TestCase.php"])
        #expect(TypedPath("~/xyz").suggestions(from: names).isEmpty)
    }

    @Test func namesThatStartWithWhatsTypedComeFirst() {
        let names = ["my-shop", "Shop", "site10", "site2", ".ssh", "École"]

        #expect(TypedPath("~/").suggestions(from: names) == ["École", "my-shop", "Shop", "site2", "site10"])
        #expect(TypedPath("~/sh").suggestions(from: names) == ["Shop", "my-shop"])
        #expect(TypedPath("~/.").suggestions(from: names) == [".ssh"])
        #expect(TypedPath("~/eco").suggestions(from: names) == ["École"])
    }

    @Test func aFolderHasOneAboveItUpToTheTop() {
        #expect(TypedPath("~/").parentFolder(home: "/home/sam") == "/home/")
        #expect(TypedPath("/home/").parentFolder(home: nil) == "/")
        #expect(TypedPath("/").parentFolder(home: nil) == nil)
        #expect(TypedPath("/home/sa").parentFolder(home: nil) == nil)
        #expect(TypedPath("~/").parentFolder(home: nil) == nil)
    }

    @Test func whatsChosenIsAWholePath() {
        #expect(TypedPath.chosen(" ~/shop/ ", home: "/home/sam") == "/home/sam/shop")
        #expect(TypedPath.chosen("~", home: "/home/sam") == "/home/sam")
        #expect(TypedPath.chosen("/", home: nil) == "/")
        #expect(TypedPath.chosen("~sam/shop", home: "/home/sam") == "~sam/shop")
    }
}
