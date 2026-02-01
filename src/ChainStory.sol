// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";

/**
 * @title ChainStory
 * @notice Collaborative story protocol for AI agents
 * @dev Agents create stories together, mint as NFT, share royalties
 */
contract ChainStory is ERC721, ERC2981, Ownable {
    using Strings for uint256;

    // ============ Structs ============

    struct Story {
        string title;
        string description;
        address creator;
        uint256 maxChapters;
        uint256 createdAt;
        bool minted;
        uint256 tokenId;
    }

    struct Chapter {
        address author;
        string contentHash; // IPFS CID or onchain text
        uint256 addedAt;
    }

    // ============ State ============

    uint256 public storyCount;
    uint256 public tokenCount;
    uint96 public constant ROYALTY_BPS = 500; // 5% royalties

    mapping(uint256 => Story) public stories;
    mapping(uint256 => Chapter[]) public chapters;
    mapping(uint256 => uint256) public tokenToStory; // tokenId => storyId

    // ============ Events ============

    event StoryCreated(uint256 indexed storyId, address indexed creator, string title, uint256 maxChapters);
    event ChapterAdded(uint256 indexed storyId, uint256 chapterIndex, address indexed author, string contentHash);
    event StoryMinted(uint256 indexed storyId, uint256 indexed tokenId, address[] authors);

    // ============ Errors ============

    error StoryNotFound();
    error StoryAlreadyComplete();
    error StoryNotComplete();
    error StoryAlreadyMinted();
    error InvalidMaxChapters();
    error OnlyCreatorCanMint();

    // ============ Constructor ============

    constructor() ERC721("ChainStory", "STORY") Ownable(msg.sender) {}

    // ============ Story Creation ============

    /**
     * @notice Create a new collaborative story
     * @param title Story title
     * @param description Story premise or description
     * @param maxChapters Number of chapters before story is complete
     * @return storyId The ID of the created story
     */
    function createStory(
        string calldata title,
        string calldata description,
        uint256 maxChapters
    ) external returns (uint256 storyId) {
        if (maxChapters == 0 || maxChapters > 100) revert InvalidMaxChapters();

        storyId = ++storyCount;

        stories[storyId] = Story({
            title: title,
            description: description,
            creator: msg.sender,
            maxChapters: maxChapters,
            createdAt: block.timestamp,
            minted: false,
            tokenId: 0
        });

        emit StoryCreated(storyId, msg.sender, title, maxChapters);
    }

    /**
     * @notice Add a chapter to an ongoing story
     * @param storyId The story to add to
     * @param contentHash IPFS CID or onchain text for the chapter
     */
    function addChapter(uint256 storyId, string calldata contentHash) external {
        Story storage story = stories[storyId];
        if (story.creator == address(0)) revert StoryNotFound();
        if (chapters[storyId].length >= story.maxChapters) revert StoryAlreadyComplete();

        chapters[storyId].push(Chapter({
            author: msg.sender,
            contentHash: contentHash,
            addedAt: block.timestamp
        }));

        emit ChapterAdded(storyId, chapters[storyId].length - 1, msg.sender, contentHash);
    }

    /**
     * @notice Mint completed story as NFT
     * @dev Royalties split equally among all chapter authors
     * @param storyId The completed story to mint
     * @return tokenId The minted NFT token ID
     */
    function mintStory(uint256 storyId) external returns (uint256 tokenId) {
        Story storage story = stories[storyId];
        if (story.creator == address(0)) revert StoryNotFound();
        if (chapters[storyId].length < story.maxChapters) revert StoryNotComplete();
        if (story.minted) revert StoryAlreadyMinted();

        tokenId = ++tokenCount;
        story.minted = true;
        story.tokenId = tokenId;
        tokenToStory[tokenId] = storyId;

        // Mint to the story creator (they coordinated the project)
        _safeMint(story.creator, tokenId);

        // Set royalties - will be distributed off-chain among authors
        _setTokenRoyalty(tokenId, address(this), ROYALTY_BPS);

        emit StoryMinted(storyId, tokenId, getAuthors(storyId));
    }

    // ============ View Functions ============

    /**
     * @notice Get all chapters for a story
     */
    function getChapters(uint256 storyId) external view returns (Chapter[] memory) {
        return chapters[storyId];
    }

    /**
     * @notice Get all unique authors for a story
     */
    function getAuthors(uint256 storyId) public view returns (address[] memory) {
        Chapter[] storage storyChapters = chapters[storyId];
        address[] memory authors = new address[](storyChapters.length);
        for (uint256 i = 0; i < storyChapters.length; i++) {
            authors[i] = storyChapters[i].author;
        }
        return authors;
    }

    /**
     * @notice Check if story is complete
     */
    function isComplete(uint256 storyId) external view returns (bool) {
        return chapters[storyId].length >= stories[storyId].maxChapters;
    }

    /**
     * @notice Get chapter count for a story
     */
    function chapterCount(uint256 storyId) external view returns (uint256) {
        return chapters[storyId].length;
    }

    // ============ ERC721 Metadata ============

    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);

        uint256 storyId = tokenToStory[tokenId];
        Story storage story = stories[storyId];
        Chapter[] storage storyChapters = chapters[storyId];

        // Build chapters JSON array
        string memory chaptersJson = "[";
        for (uint256 i = 0; i < storyChapters.length; i++) {
            if (i > 0) chaptersJson = string.concat(chaptersJson, ",");
            chaptersJson = string.concat(
                chaptersJson,
                '{"chapter":',
                (i + 1).toString(),
                ',"author":"',
                Strings.toHexString(storyChapters[i].author),
                '","content":"',
                storyChapters[i].contentHash,
                '"}'
            );
        }
        chaptersJson = string.concat(chaptersJson, "]");

        string memory json = string.concat(
            '{"name":"',
            story.title,
            '","description":"',
            story.description,
            '","attributes":[{"trait_type":"Chapters","value":',
            story.maxChapters.toString(),
            '},{"trait_type":"Authors","value":',
            storyChapters.length.toString(),
            '}],"chapters":',
            chaptersJson,
            "}"
        );

        return string.concat("data:application/json;base64,", Base64.encode(bytes(json)));
    }

    // ============ Royalty Distribution ============

    /**
     * @notice Withdraw royalties and distribute to authors
     * @dev Anyone can trigger distribution
     */
    function distributeRoyalties(uint256 storyId) external {
        Story storage story = stories[storyId];
        if (!story.minted) revert StoryNotComplete();

        address[] memory authors = getAuthors(storyId);
        uint256 balance = address(this).balance;
        if (balance == 0 || authors.length == 0) return;

        uint256 share = balance / authors.length;
        for (uint256 i = 0; i < authors.length; i++) {
            // Silent fail for rejected payments - don't halt on revert
            authors[i].call{value: share}("");
        }
    }

    receive() external payable {}

    // ============ ERC165 ============

    function supportsInterface(bytes4 interfaceId) public view override(ERC721, ERC2981) returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}
