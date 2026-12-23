Toy packages for the tests of WS8 (session, net, player). They have the contracts of `docs/ARCHITECTURE.md` §10 for what the
session calls, and small but real whole-number state behind them: every call changes something that the check value shows. A test names
them in its first lines instead of the real packages:

    import world from "./toy/world";

Results of the "chips" come four ticks later, and sometimes later than asked for (`matter::slow`), as on a real device.
