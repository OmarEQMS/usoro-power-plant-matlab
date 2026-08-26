# `linearization` — Jacobian linearization and eigenvalue analysis

Port of the stability workflow used in the Ray (1976) HTGR replication
(`../ray_github`: `model.Plant.linearize` / `jacobianX` +
`test.test_eigenvalues`) to the Usoro 47-state drum boiler–turbine plant.

```matlab
addpath src
R = linearization.run_eigenanalysis();          % 100, 77.5 and 50% load
T = linearization.elimination_test(100, 2);     % what drives mode #2?
```

Figures and `linear_models.mat` land in `out/linearization/`.
77.5% and 50% need `src/tools/trim_operating_points.m` to have been run once.

## The method, in Ray's four steps

| Step | Ray (`+model/Plant.m`) | Usoro (here) |
|---|---|---|
| 1. explicit `xdot = f(x,u)` | `Plant.f(t,x,u)`, `u` = 6 valve areas | `Linearizer.f(x,u)`, `u = [ldc; nelec; velec]` |
| 2. polish the operating point | `Plant.trim` — damped Newton on the FD Jacobian | `Linearizer.trim` — the same, **projected** onto the limiter box |
| 3. `A,B,C,D` by central differences | `Plant.linearize` | `Linearizer.linearize` |
| 4. `eig(A)` → verdict | `test_eigenvalues` | `run_eigenanalysis` + `ModalAnalysis` |

The finite-difference step is `max(1e-6·|x_i|, 1e-8)` in both, and the
resulting eigenvalues are stable to six digits across `relStep` from
`1e-5` to `1e-8`.

## Three things Usoro needs that Ray did not

**The model is closed loop.** Ray's 40 states are all process, so his
`eig(A)` is the *open-loop* plant and his headline result is a plant
bifurcation. Usoro's 47 states are 23 process + 24 analog-controller
states, so `eig(A)` here is the spectrum of the **regulated** unit: the
boiler-following control system is inside the loop and every verdict
below is a verdict about plant *and* controller together.

**Hard limiters everywhere.** `XDUCER`/`LIMCHK`/`CHECK` make `f`
piecewise smooth. Two consequences are handled explicitly:

- A state sitting on its own bound with a derivative pushing outward is
  not a dynamic degree of freedom — `Simulator` writes it back every
  step. `Linearizer.railedStates` finds these and `info.free` drops them
  from the analysed subsystem. (Same device as Ray's App. H "freeze the
  state and re-run QR".)
- The **air/fuel cross-limit** (`c2ar = max(cbmd,cwfl)`,
  `c2fl = min(cbmd,cwar)` in `ControlSystem`) is *active at every steady
  state* — boiler-master, fuel and air demand coincide there by
  construction. The operating point therefore lies exactly on a switching
  surface and the combustion loop has two local linearizations.
  `jacobianX(x, u, branch)` takes `'central'`, `'forward'` or
  `'backward'`, and `run_eigenanalysis` reports all three so you can see
  which conclusions depend on the branch and which do not.

**A structurally frozen state.** `c2gr`, the gas-recirculation
integrator, only acts while the burner tilt is outside its ±5° deadband,
so its derivative row is *identically zero* at every steady state. It
produces an exact zero eigenvalue that is uncontrollable from `u` — the
eigen-analytic version of the path-dependence `docs/model.md` reports for
the gas-recirculation level. This is Usoro's counterpart of Ray's
uncontrollable `PGV1`.

## What the analysis finds

```
load[%]  ldc[V]    slowest Re      swing Re  swing Im   max|lam| stiffness    RK4 |R|  #RHP
    100  5.0000  +1.88497e-03  +1.88497e-03   10.2340      10.23      5429   0.993225     2
   77.5  3.8750  +2.02781e-03  +2.02781e-03   10.5588      10.56      5207   0.991879     2
     50  2.5000  -1.41543e-03  +2.04997e-03   10.8211      10.82      7645   0.990634     2
```

**The electromechanical swing pair is weakly unstable, and RK4 hides it.**
The swing equation carries no damping term by construction (thesis
pp. 152–153), so the pair's real part comes entirely from the governor
loop it is closed through — and that real part is slightly *positive*
(≈ +2·10⁻³ 1/s, doubling time ≈ 6 min) at all three load levels. The
frequency, 10.2–10.8 rad/s ≈ 1.63–1.72 Hz, is the one implied by the
`kjtre/32.174` inertia correction (`docs/model.md`).

It never shows up in a simulation because the classic RK4 amplification
factor at `Ts = 0.1 s` is `|R(Ts·λ)| ≈ 0.991–0.993` per step: the
integrator damps the mode about five times faster than the model grows
it. `ModalAnalysis.rk4Amplification` computes this, and it is the
quantitative version of the note in `docs/model.md` that the swing
envelope growth "disappears" once the inertia is corrected — the
integrator is doing that, not the plant.

**The steam chest is the destabilizing path.** `elimination_test(100, 2)`
freezes candidate states one at a time:

```
frozen_state  participation  nearest_Re   mode_survives  mode_stabilized
  ntr             0.4998      -0.41091        false           false
  delta           0.49977     -0.037533       false           false
  rsco            0.00021726  -0.00031388     true            true
  cacvd           0.00018537   3.5412e-07     true            false
```

The mode *lives* in `ntr`/`delta` (freezing either destroys it), but
freezing `rsco` — the steam-chest density — leaves it in place and moves
it into the left half plane, and freezing `cacvd` — the governor-valve
demand lag — puts it exactly on the axis. So the loop is
speed → governor valve → chest filling lag → HP torque, whose phase lag
at ≈10 rad/s reads as negative damping. Nothing in the boiler is
involved.

**Stiffness ≈ 5000–7600 : 1**, comparable to Ray's ≈3000–4000 : 1, and
for the same structural reason: hours-long enthalpy and level modes
against a shaft that answers in tenths of a second.

**Everything else is stable and slow.** Of the 47 modes, 44 sit in the
left half plane at every load; the slow end is deaerator density,
economizer enthalpy and the feedwater/deaerator level integrators, with
time constants of 100–700 s.

## Files

| File | What it is |
|---|---|
| `Linearizer.m` | `f`, `g`, `trim`, `jacobianX`, `jacobianU`, `linearize`, limiter bookkeeping |
| `OperatingPoints.m` | operating state + `u = [ldc; nelec; velec]` per load level |
| `ModalAnalysis.m` | participation factors, mode table, PBH test, RK4 amplification, scaling |
| `run_eigenanalysis.m` | the driver: trim → `A,B,C,D` → spectrum → report → figures |
| `elimination_test.m` | Ray App. H freeze-a-state attribution, plus a "what stabilizes it" column |
| `plot_spectrum.m` | eigenvalue map, eigenvalues vs load, participation heat map |

## Caveats

- The verdicts are for the model as coded, including the calibrated fan
  ΔP coefficients and the `kjtre` correction documented in
  `docs/model.md`. The thesis itself publishes no eigenvalue tables, so
  unlike Ray's replication there is nothing here to check against.
- The cross-limit branch sensitivity is a property of the operating
  point, not a numerical defect: `forward` and `backward` genuinely give
  different combustion-loop verdicts (2–4 RHP eigenvalues). Only the
  swing pair is branch-independent — it is the same to five digits in
  all three branches.
- `railedStates` uses `Simulator`'s limiter semantics; `Linearizer.f`
  does *not* apply `clampStates`, exactly as `Simulator.derivative`
  does not.
