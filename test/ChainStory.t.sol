// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test, console2} from "forge-std/Test.sol";
import {ChainStory} from "../src/ChainStory.sol";

contract ChainStoryTest is Test {
    ChainStory public story;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address charlie = makeAddr("charlie");

    function setUp() public {
        story = new ChainStory();
    }

    function test_CreateStory() public {
        vm.prank(alice);
        uint256 storyId = story.createStory("Dragon Tales", "A story about dragons", 3);

        assertEq(storyId, 1);
        (
            string memory title,
            string memory description,
            address creator,
            uint256 maxChapters,
            ,
            bool minted,
        ) = story.stories(storyId);

        assertEq(title, "Dragon Tales");
        assertEq(description, "A story about dragons");
        assertEq(creator, alice);
        assertEq(maxChapters, 3);
        assertFalse(minted);
    }

    function test_AddChapters() public {
        // Create story
        vm.prank(alice);
        uint256 storyId = story.createStory("Dragon Tales", "A collaborative dragon story", 3);

        // Add chapters from different authors
        vm.prank(alice);
        story.addChapter(storyId, "QmChapter1IPFS...");

        vm.prank(bob);
        story.addChapter(storyId, "QmChapter2IPFS...");

        vm.prank(charlie);
        story.addChapter(storyId, "QmChapter3IPFS...");

        // Check chapter count
        assertEq(story.chapterCount(storyId), 3);
        assertTrue(story.isComplete(storyId));

        // Check authors
        address[] memory authors = story.getAuthors(storyId);
        assertEq(authors.length, 3);
        assertEq(authors[0], alice);
        assertEq(authors[1], bob);
        assertEq(authors[2], charlie);
    }

    function test_CannotAddToCompleteStory() public {
        vm.startPrank(alice);
        uint256 storyId = story.createStory("Short Story", "One chapter only", 1);
        story.addChapter(storyId, "QmOnlyChapter...");
        vm.stopPrank();

        // Try to add another chapter
        vm.prank(bob);
        vm.expectRevert(ChainStory.StoryAlreadyComplete.selector);
        story.addChapter(storyId, "QmExtraChapter...");
    }

    function test_MintStory() public {
        // Create and complete story
        vm.prank(alice);
        uint256 storyId = story.createStory("Dragon Tales", "A collaborative story", 2);

        vm.prank(alice);
        story.addChapter(storyId, "Chapter 1: The Beginning");

        vm.prank(bob);
        story.addChapter(storyId, "Chapter 2: The End");

        // Mint as NFT
        vm.prank(alice);
        uint256 tokenId = story.mintStory(storyId);

        assertEq(tokenId, 1);
        assertEq(story.ownerOf(tokenId), alice);

        // Check story is marked as minted
        (,,,,,bool minted,) = story.stories(storyId);
        assertTrue(minted);
    }

    function test_CannotMintIncompleteStory() public {
        vm.prank(alice);
        uint256 storyId = story.createStory("Unfinished", "Needs more chapters", 3);

        vm.prank(alice);
        story.addChapter(storyId, "Only one chapter");

        vm.prank(alice);
        vm.expectRevert(ChainStory.StoryNotComplete.selector);
        story.mintStory(storyId);
    }

    function test_CannotMintTwice() public {
        vm.prank(alice);
        uint256 storyId = story.createStory("One Time", "Mint once only", 1);

        vm.prank(alice);
        story.addChapter(storyId, "The only chapter");

        vm.prank(alice);
        story.mintStory(storyId);

        vm.prank(alice);
        vm.expectRevert(ChainStory.StoryAlreadyMinted.selector);
        story.mintStory(storyId);
    }

    function test_TokenURI() public {
        vm.prank(alice);
        uint256 storyId = story.createStory("Test Story", "A test description", 2);

        vm.prank(alice);
        story.addChapter(storyId, "QmFirstChapter");

        vm.prank(bob);
        story.addChapter(storyId, "QmSecondChapter");

        vm.prank(alice);
        uint256 tokenId = story.mintStory(storyId);

        string memory uri = story.tokenURI(tokenId);
        assertTrue(bytes(uri).length > 0);
        // URI should be base64 encoded JSON
        assertTrue(_startsWith(uri, "data:application/json;base64,"));
    }

    function test_RoyaltiesSetOnMint() public {
        vm.prank(alice);
        uint256 storyId = story.createStory("Royalty Story", "Testing royalties", 1);

        vm.prank(alice);
        story.addChapter(storyId, "Single chapter");

        vm.prank(alice);
        uint256 tokenId = story.mintStory(storyId);

        // Check royalty info (5% = 500 bps)
        (address receiver, uint256 royaltyAmount) = story.royaltyInfo(tokenId, 10000);
        assertEq(receiver, address(story)); // Royalties go to contract
        assertEq(royaltyAmount, 500); // 5% of 10000
    }

    function test_DistributeRoyalties() public {
        vm.prank(alice);
        uint256 storyId = story.createStory("Shared Royalties", "Testing distribution", 2);

        vm.prank(alice);
        story.addChapter(storyId, "Chapter by Alice");

        vm.prank(bob);
        story.addChapter(storyId, "Chapter by Bob");

        vm.prank(alice);
        story.mintStory(storyId);

        // Send some ETH to the contract as "royalties"
        vm.deal(address(story), 1 ether);

        uint256 aliceBalanceBefore = alice.balance;
        uint256 bobBalanceBefore = bob.balance;

        // Distribute
        story.distributeRoyalties(storyId);

        // Each should receive 0.5 ETH
        assertEq(alice.balance - aliceBalanceBefore, 0.5 ether);
        assertEq(bob.balance - bobBalanceBefore, 0.5 ether);
    }

    // Helper function
    function _startsWith(string memory str, string memory prefix) internal pure returns (bool) {
        bytes memory strBytes = bytes(str);
        bytes memory prefixBytes = bytes(prefix);
        if (strBytes.length < prefixBytes.length) return false;
        for (uint256 i = 0; i < prefixBytes.length; i++) {
            if (strBytes[i] != prefixBytes[i]) return false;
        }
        return true;
    }
}
