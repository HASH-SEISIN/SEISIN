// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {SeisinEscrow} from "../src/SeisinEscrow.sol";
import {MockTao} from "./MockTao.sol";

/// transfer credits one wei less than it debits. transferFrom moves the full amount.
contract SkimTao {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            require(allowed >= amount, "allowance");
            allowance[from][msg.sender] = allowed - amount;
        }
        require(balanceOf[from] >= amount, "balance");
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(amount > 0 && balanceOf[msg.sender] >= amount, "balance");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount - 1;
        return true;
    }
}

contract ScriptedTao {
    enum Mode {
        Normal,
        Reenter,
        Short,
        FalseReturn
    }

    Mode public mode;
    SeisinEscrow public box;
    uint256 public attackId;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function arm(Mode mode_, SeisinEscrow box_, uint256 id) external {
        mode = mode_;
        box = box_;
        attackId = id;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            require(allowed >= amount, "allowance");
            allowance[from][msg.sender] = allowed - amount;
        }
        if (mode == Mode.Reenter) box.release(attackId);
        require(balanceOf[from] >= amount, "balance");
        balanceOf[from] -= amount;
        balanceOf[to] += mode == Mode.Short ? amount - 1 : amount;
        return mode != Mode.FalseReturn;
    }
}

contract GreedyPayee {
    SeisinEscrow internal immutable ESCROW;
    uint256 internal target;

    constructor(SeisinEscrow escrow) {
        ESCROW = escrow;
    }

    function aim(uint256 id) external {
        target = id;
    }

    function onToken() external {
        ESCROW.decline(target);
    }
}

contract SeisinEscrowTest is Test {
    uint256 internal constant UNIT = 1 ether;
    SeisinEscrow internal escrow;
    MockTao internal tao;
    address internal payer = makeAddr("payer");
    address internal payee = makeAddr("payee");
    address internal stranger = makeAddr("stranger");
    bytes internal terms = "summarise 40 filings, deliver json";
    bytes32 internal salt = keccak256("salt");
    bytes32 internal termsHash;
    uint64 internal deadline;

    function setUp() public {
        tao = new MockTao();
        escrow = new SeisinEscrow(address(tao));
        tao.mint(payer, 10 * UNIT);
        vm.prank(payer);
        tao.approve(address(escrow), type(uint256).max);
        termsHash = keccak256(bytes.concat(salt, terms));
        deadline = uint64(block.timestamp + 1 days);
    }

    function _open(uint256 amount) internal returns (uint256 id) {
        vm.prank(payer);
        id = escrow.open(payee, amount, termsHash, deadline);
    }

    function test_openHoldsTheSameAmount() public {
        uint256 id = _open(UNIT);
        (address p, address q, uint256 amount, bytes32 hash, uint64 due, SeisinEscrow.State state) = escrow.claims(id);
        assertEq(p, payer);
        assertEq(q, payee);
        assertEq(amount, UNIT);
        assertEq(hash, termsHash);
        assertEq(due, deadline);
        assertEq(uint8(state), uint8(SeisinEscrow.State.Open));
        assertEq(escrow.locked(), UNIT);
        assertEq(escrow.outstanding(), UNIT);
        assertEq(tao.balanceOf(address(escrow)), UNIT);
        assertEq(tao.balanceOf(payer), 9 * UNIT);
        assertTrue(escrow.booksMatch());
    }

    function test_secondOpenGetsNextId() public {
        assertEq(_open(UNIT), 0);
        assertEq(_open(2 * UNIT), 1);
        assertEq(escrow.nextId(), 2);
        assertEq(escrow.locked(), 3 * UNIT);
    }

    function test_openRejectsBadInput() public {
        vm.startPrank(payer);
        vm.expectRevert(SeisinEscrow.ZeroValue.selector);
        escrow.open(payee, 0, termsHash, deadline);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.BadPayee.selector, address(0)));
        escrow.open(address(0), UNIT, termsHash, deadline);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.BadPayee.selector, payer));
        escrow.open(payer, UNIT, termsHash, deadline);
        vm.expectRevert(
            abi.encodeWithSelector(SeisinEscrow.BadDeadline.selector, uint64(block.timestamp), block.timestamp)
        );
        escrow.open(payee, UNIT, termsHash, uint64(block.timestamp));
        vm.stopPrank();
    }

    function test_rejectsZeroToken() public {
        vm.expectRevert(SeisinEscrow.BadToken.selector);
        new SeisinEscrow(address(0));
    }

    function test_releasePaysThePayee() public {
        uint256 id = _open(UNIT);
        vm.prank(payer);
        escrow.release(id);
        assertEq(tao.balanceOf(payee), UNIT);
        assertEq(escrow.locked(), 0);
        assertEq(tao.balanceOf(address(escrow)), 0);
        assertTrue(escrow.booksMatch());
    }

    function test_onlyPayerReleases() public {
        uint256 id = _open(UNIT);
        vm.prank(payee);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.NotPayer.selector, payee, payer));
        escrow.release(id);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.NotPayer.selector, stranger, payer));
        escrow.release(id);
    }

    function test_declineReturnsToThePayer() public {
        uint256 id = _open(UNIT);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.NotPayee.selector, stranger, payee));
        escrow.decline(id);
        vm.prank(payee);
        escrow.decline(id);
        assertEq(tao.balanceOf(payer), 10 * UNIT);
        assertEq(tao.balanceOf(payee), 0);
        assertTrue(escrow.booksMatch());
    }

    function test_refundOnlyAfterDeadline() public {
        uint256 id = _open(UNIT);
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.TooEarly.selector, deadline, block.timestamp));
        escrow.refund(id);
        vm.warp(deadline);
        vm.prank(stranger);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.NotPayer.selector, stranger, payer));
        escrow.refund(id);
        vm.prank(payer);
        escrow.refund(id);
        assertEq(tao.balanceOf(payer), 10 * UNIT);
        assertEq(escrow.locked(), 0);
    }

    function test_closedClaimCannotMoveAgain() public {
        uint256 id = _open(UNIT);
        vm.prank(payer);
        escrow.release(id);
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.ClaimClosed.selector, id));
        escrow.release(id);
        vm.prank(payee);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.ClaimClosed.selector, id));
        escrow.decline(id);
        vm.warp(deadline);
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.ClaimClosed.selector, id));
        escrow.refund(id);
        assertEq(tao.balanceOf(payee), UNIT);
    }

    function test_unknownIdReverts() public {
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.UnknownClaim.selector, 7));
        escrow.release(7);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.UnknownClaim.selector, 7));
        escrow.termsMatch(7, terms, salt);
    }

    function test_termsMatchOnlyWithTheRightTermsAndSalt() public {
        uint256 id = _open(UNIT);
        assertTrue(escrow.termsMatch(id, terms, salt));
        assertFalse(escrow.termsMatch(id, "other terms", salt));
        assertFalse(escrow.termsMatch(id, terms, keccak256("other salt")));
    }

    function test_rejectsUnsolicitedEth() public {
        vm.deal(payer, 1 ether);
        vm.prank(payer);
        (bool ok,) = address(escrow).call{value: 1 ether}("");
        assertFalse(ok);
        assertEq(address(escrow).balance, 0);
        assertTrue(escrow.booksMatch());
    }

    function test_reentrantPayeeCannotTakeTwice() public {
        GreedyPayee greedy = new GreedyPayee(escrow);
        tao.setHook(address(greedy));
        vm.startPrank(payer);
        uint256 first = escrow.open(address(greedy), UNIT, termsHash, deadline);
        uint256 second = escrow.open(address(greedy), UNIT, termsHash, deadline);
        greedy.aim(second);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.TransferFailed.selector, address(greedy), UNIT));
        escrow.release(first);
        vm.stopPrank();
        assertEq(tao.balanceOf(address(greedy)), 0);
        assertEq(escrow.locked(), 2 * UNIT);
        assertTrue(escrow.booksMatch());
    }

    function testFuzz_booksMatchAfterAnyOutcome(uint96 a, uint96 b, uint8 outcome) public {
        uint256 x = bound(a, 1, 4 * UNIT);
        uint256 y = bound(b, 1, 4 * UNIT);
        uint256 first = _open(x);
        uint256 second = _open(y);
        if (outcome % 3 == 0) {
            vm.prank(payer);
            escrow.release(first);
        } else if (outcome % 3 == 1) {
            vm.prank(payee);
            escrow.decline(first);
        } else {
            vm.warp(deadline);
            vm.prank(payer);
            escrow.refund(first);
        }
        assertEq(escrow.locked(), y);
        assertEq(escrow.outstanding(), y);
        assertEq(tao.balanceOf(address(escrow)), y);
        assertTrue(escrow.booksMatch());
        vm.prank(payer);
        escrow.release(second);
        assertEq(escrow.locked(), 0);
        assertEq(tao.balanceOf(address(escrow)), 0);
        assertEq(tao.balanceOf(payer) + tao.balanceOf(payee), 10 * UNIT);
    }

    function test_directTransferIsNotAClaim() public {
        vm.prank(payer);
        tao.transfer(address(escrow), UNIT);
        assertEq(escrow.locked(), 0);
        assertEq(escrow.nextId(), 0);
        assertEq(tao.balanceOf(address(escrow)), UNIT);
        assertTrue(escrow.booksMatch());
    }

    function test_releaseToTheEscrowSticksTheBalance() public {
        vm.prank(payer);
        uint256 id = escrow.open(address(escrow), UNIT, termsHash, deadline);
        vm.prank(payer);
        escrow.release(id);
        assertEq(escrow.locked(), 0);
        assertEq(tao.balanceOf(address(escrow)), UNIT);
        assertTrue(escrow.booksMatch());
    }

    function test_releaseToTheTokenCreditsTheToken() public {
        vm.prank(payer);
        uint256 id = escrow.open(address(tao), UNIT, termsHash, deadline);
        vm.prank(payer);
        escrow.release(id);
        assertEq(escrow.locked(), 0);
        assertEq(tao.balanceOf(address(escrow)), 0);
        assertEq(tao.balanceOf(address(tao)), UNIT);
        assertTrue(escrow.booksMatch());
    }

    function _scripted(ScriptedTao.Mode mode) internal returns (ScriptedTao token, SeisinEscrow box) {
        token = new ScriptedTao();
        box = new SeisinEscrow(address(token));
        token.mint(payer, UNIT);
        vm.prank(payer);
        token.approve(address(box), UNIT);
        token.arm(mode, box, 0);
    }

    function _openRollsBack(ScriptedTao.Mode mode) internal {
        (ScriptedTao token, SeisinEscrow box) = _scripted(mode);
        vm.prank(payer);
        vm.expectRevert(abi.encodeWithSelector(SeisinEscrow.TransferFailed.selector, payer, UNIT));
        box.open(payee, UNIT, termsHash, deadline);
        assertEq(box.nextId(), 0);
        assertEq(token.balanceOf(payer), UNIT);
        assertEq(token.balanceOf(address(box)), 0);
    }

    function test_shortIncomingTransferRollsBack() public {
        _openRollsBack(ScriptedTao.Mode.Short);
    }

    function test_falseReturnRollsBack() public {
        _openRollsBack(ScriptedTao.Mode.FalseReturn);
    }

    function test_reenterDuringPullRollsBack() public {
        _openRollsBack(ScriptedTao.Mode.Reenter);
    }

    function test_shortOutgoingTransferStillCloses() public {
        SkimTao skim = new SkimTao();
        SeisinEscrow box = new SeisinEscrow(address(skim));
        skim.mint(payer, UNIT);
        vm.prank(payer);
        skim.approve(address(box), UNIT);
        vm.prank(payer);
        uint256 id = box.open(payee, UNIT, termsHash, deadline);
        vm.prank(payer);
        box.release(id);
        assertEq(skim.balanceOf(payee), UNIT - 1);
        assertEq(skim.balanceOf(address(box)), 0);
        assertEq(box.locked(), 0);
        assertTrue(box.booksMatch());
    }
}
