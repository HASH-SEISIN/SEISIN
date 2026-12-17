// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

library SeisinTao {
    /// Bridged Bittensor TAO on Robinhood Chain (chain id 4663), read 2026-12-15: symbol TAO, 18 decimals.
    /// ForeverMoney CCIP representation; not native Finney SS58 TAO.
    address internal constant TAO = 0xf3081494B87e8D5fb7960f066E931D1D0e6E3d67;
}

interface IEscrowToken {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

/// A payer holds TAO for a payee under sealed terms.
/// The chain stores only the hash of the terms. The amount and both addresses are public.
/// locked and outstanding are the same number; the TAO balance must cover it.
/// Gas on Robinhood Chain is still ETH. This contract never takes ETH.
contract SeisinEscrow {
    enum State {
        None,
        Open,
        Released,
        Refunded
    }

    struct Claim {
        address payer;
        address payee;
        uint256 amount;
        bytes32 termsHash;
        uint64 deadline;
        State state;
    }

    address public constant TAO = SeisinTao.TAO;

    IEscrowToken public immutable token;
    uint256 public locked;
    uint256 public outstanding;
    uint256 public nextId;
    bool private entered;
    mapping(uint256 id => Claim) public claims;

    error BadToken();
    error ZeroValue();
    error BadPayee(address payee);
    error BadDeadline(uint64 deadline, uint256 nowTime);
    error UnknownClaim(uint256 id);
    error ClaimClosed(uint256 id);
    error NotPayer(address sender, address payer);
    error NotPayee(address sender, address payee);
    error TooEarly(uint64 deadline, uint256 nowTime);
    error Unsolicited();
    error BooksDiffer(uint256 locked_, uint256 outstanding_, uint256 balance);
    error TransferFailed(address who, uint256 amount);
    error Reentrant();

    event Opened(
        uint256 indexed id, address indexed payer, address indexed payee, uint256 amount, bytes32 termsHash, uint64 deadline
    );
    event Released(uint256 indexed id, address indexed payee, uint256 amount);
    event Refunded(uint256 indexed id, address indexed payer, uint256 amount);

    constructor(address token_) {
        if (token_ == address(0)) revert BadToken();
        token = IEscrowToken(token_);
    }

    modifier guarded() {
        if (entered) revert Reentrant();
        entered = true;
        _;
        entered = false;
    }

    function open(address payee, uint256 amount, bytes32 termsHash, uint64 deadline) external guarded returns (uint256 id) {
        if (amount == 0) revert ZeroValue();
        if (payee == address(0) || payee == msg.sender) revert BadPayee(payee);
        if (deadline <= block.timestamp) revert BadDeadline(deadline, block.timestamp);
        id = nextId++;
        claims[id] = Claim({
            payer: msg.sender,
            payee: payee,
            amount: amount,
            termsHash: termsHash,
            deadline: deadline,
            state: State.Open
        });
        locked += amount;
        outstanding += amount;
        emit Opened(id, msg.sender, payee, amount, termsHash, deadline);
        _take(msg.sender, amount);
        _checkBooks();
    }

    function release(uint256 id) external guarded {
        Claim storage claim = _openClaim(id);
        if (msg.sender != claim.payer) revert NotPayer(msg.sender, claim.payer);
        uint256 amount = _close(claim, State.Released);
        emit Released(id, claim.payee, amount);
        _pay(claim.payee, amount);
    }

    function decline(uint256 id) external guarded {
        Claim storage claim = _openClaim(id);
        if (msg.sender != claim.payee) revert NotPayee(msg.sender, claim.payee);
        uint256 amount = _close(claim, State.Refunded);
        emit Refunded(id, claim.payer, amount);
        _pay(claim.payer, amount);
    }

    function refund(uint256 id) external guarded {
        Claim storage claim = _openClaim(id);
        if (msg.sender != claim.payer) revert NotPayer(msg.sender, claim.payer);
        if (block.timestamp < claim.deadline) revert TooEarly(claim.deadline, block.timestamp);
        uint256 amount = _close(claim, State.Refunded);
        emit Refunded(id, claim.payer, amount);
        _pay(claim.payer, amount);
    }

    function termsMatch(uint256 id, bytes calldata terms, bytes32 salt) external view returns (bool) {
        Claim storage claim = claims[id];
        if (claim.state == State.None) revert UnknownClaim(id);
        return keccak256(bytes.concat(salt, terms)) == claim.termsHash;
    }

    function booksMatch() public view returns (bool) {
        return locked == outstanding && token.balanceOf(address(this)) >= locked;
    }

    receive() external payable {
        revert Unsolicited();
    }

    function _openClaim(uint256 id) internal view returns (Claim storage claim) {
        claim = claims[id];
        if (claim.state == State.None) revert UnknownClaim(id);
        if (claim.state != State.Open) revert ClaimClosed(id);
    }

    function _close(Claim storage claim, State to) internal returns (uint256 amount) {
        amount = claim.amount;
        claim.state = to;
        locked -= amount;
        outstanding -= amount;
    }

    function _take(address from, uint256 amount) internal {
        uint256 before = token.balanceOf(address(this));
        _call(abi.encodeCall(IEscrowToken.transferFrom, (from, address(this), amount)), from, amount);
        if (token.balanceOf(address(this)) - before != amount) revert TransferFailed(from, amount);
    }

    function _pay(address to, uint256 amount) internal {
        _call(abi.encodeCall(IEscrowToken.transfer, (to, amount)), to, amount);
        _checkBooks();
    }

    function _call(bytes memory data, address who, uint256 amount) internal {
        (bool ok, bytes memory ret) = address(token).call(data);
        if (!ok || (ret.length != 0 && !abi.decode(ret, (bool)))) revert TransferFailed(who, amount);
    }

    function _checkBooks() internal view {
        if (!booksMatch()) revert BooksDiffer(locked, outstanding, token.balanceOf(address(this)));
    }
}