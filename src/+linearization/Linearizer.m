classdef Linearizer < handle
%LINEARIZER Numerical linearization of the 47-state Usoro closed-loop plant.
%   Mirrors the stability workflow of the Ray (1976) HTGR replication
%   (../ray_github: model.Plant.linearize / jacobianX + test.test_eigenvalues):
%
%     1. write the model as an explicit  xdot = f(x,u)  with a *named*
%        input vector,
%     2. polish the operating point into a true equilibrium (Newton on the
%        finite-difference Jacobian),
%     3. build A = df/dx, B = df/du, C = dg/dx, D = dg/du by central
%        differences,
%     4. eig(A) -> modes, stability verdict, stiffness.
%
%   Two things make Usoro harder than Ray and are handled explicitly here:
%
%   * The model is CLOSED LOOP. Ray's 40 states are all process; Usoro's
%     47 are 23 process + 24 analog-controller states, so eig(A) is the
%     spectrum of the *regulated* unit, not of the bare boiler-turbine.
%   * The controller is full of hard limiters (XDUCER / LIMCHK / CHECK).
%     A state sitting on a rail is not a differentiable point, and it is
%     not a dynamic degree of freedom either - the limiter write-back in
%     model.Simulator holds it there. Such states are detected, frozen and
%     removed from the analysed subsystem: the same device Ray's thesis
%     App. H used to attribute a mode to a state.
%
%   The input vector is
%       u = [ldc; nelec; velec]
%   the LDC load-demand signal [1-5 V], the grid synchronous speed
%   [rad/s] and the line voltage [V] - exactly the three exogenous signals
%   model.LoadProfile and model.GridProfile drive in the thesis tests.
%
%   Example:
%       lin = linearization.Linearizer();
%       [x0, u0] = linearization.OperatingPoints.load(100);
%       [xeq, tinfo] = lin.trim(x0, u0);
%       [A, B, C, D, info] = lin.linearize(xeq, u0);
%       lam = eig(A(info.free, info.free));
%
%   See also linearization.OperatingPoints, linearization.run_eigenanalysis.

    properties (SetAccess = immutable)
        par     model.Parameters
        plant   model.PowerPlant
        control model.ControlSystem
    end

    properties
        relStep (1,1) double = 1e-6   % relative finite-difference step
        absStep (1,1) double = 1e-8   % floor on the finite-difference step
        kinkTol (1,1) double = 1e-2   % relative disagreement of the two
                                      % one-sided slopes above which a
                                      % coordinate is flagged as crossing
                                      % a limiter breakpoint
        railTol (1,1) double = 1e-7   % distance to a bound counted as "on it"
    end

    methods
        function obj = Linearizer(par, control)
            arguments
                par     (1,1) model.Parameters    = model.Parameters()
                control (1,1) model.ControlSystem = model.ControlSystem(par)
            end
            obj.par     = par;
            obj.plant   = model.PowerPlant(par);
            obj.control = control;
            % The rate feedforwards are backward differences of the last
            % committed step; at an equilibrium they are zero. Clearing
            % them makes every derivative evaluation below a pure function
            % of (x,u) - otherwise the "Jacobian" would depend on whatever
            % trajectory last touched this controller object.
            obj.control.resetRates();
        end

        function [xdot, sig, uact] = f(obj, x, uv)
            %F Closed-loop state derivative xdot = f(x,u), 47x1.
            %   uv = [ldc; nelec; velec]. Pure function of (x,uv): the
            %   controller rate memory is never advanced (commitDt = 0).
            s    = model.StateVector.unpack(x);
            uact = obj.control.actuatorCommands(s);
            grid = struct('nelec', uv(2), 'velec', uv(3));
            [xdot, sig] = obj.plant.evaluate(s, uact, grid);
            xdot = xdot + obj.control.derivatives(s, uact, sig, uv(1), 0);
        end

        function [y, sig, uact] = g(obj, x, uv)
            %G Output map y = g(x,u), 12x1 (see outputNames/outputLabels).
            [~, sig, uact] = obj.f(x, uv);
            sv = model.StateVector;
            y = [sig.mwo;      % gross turbine-generator output   [MW]
                 sig.mwgn;     % power delivered to the grid      [MW]
                 sig.psso;     % throttle / SH outlet pressure    [psia]
                 sig.tsso;     % main steam temperature           [degR]
                 sig.trho;     % hot reheat temperature           [degR]
                 sig.pdrs;     % drum pressure                    [psia]
                 x(sv.NTR);    % shaft speed                      [rad/s]
                 x(sv.VDRW);   % drum water volume                [ft^3]
                 x(sv.VDEW);   % deaerator water volume           [ft^3]
                 sig.wfw;      % feedwater flow                   [lb/s]
                 uact.wfl;     % fuel flow                        [lb/s]
                 sig.war];     % combustion air flow              [lb/s]
        end

        function [A, info] = jacobianX(obj, x0, u0, branch)
            %JACOBIANX A = df/dx by finite differences, with kink diagnostics.
            %   branch selects which slope is kept where the two one-sided
            %   slopes differ:
            %     'central'  (default) their average - the Filippov-style
            %                compromise, and exact wherever f is smooth;
            %     'forward'  the slope for a positive perturbation;
            %     'backward' the slope for a negative perturbation.
            %   The distinction matters here because the Usoro air/fuel
            %   cross-limit (max/min selects on cbmd, ControlSystem lines
            %   ~126-150) is *active* at every steady state - fuel demand,
            %   air demand and boiler-master demand coincide there - so
            %   the combustion loop genuinely has two local linearizations.
            %   Use branch sensitivity as a result, not as an error:
            %   see linearization.run_eigenanalysis.
            %
            %   info.kink lists coordinates where the two one-sided slopes
            %   differ by more than kinkTol relative to the largest slope
            %   in that column; info.kinkSize is that relative gap. For a
            %   coordinate sitting on its own admissible bound the slope
            %   pointing back into the box always wins, whatever `branch`
            %   says - the model cannot go the other way.
            arguments
                obj
                x0 (:,1) double
                u0 (:,1) double
                branch (1,:) char {mustBeMember(branch, ...
                    {'central','forward','backward'})} = 'central'
            end
            nx = numel(x0);
            A  = zeros(nx);
            f0 = obj.f(x0, u0);
            [lo, hi] = linearization.Linearizer.stateBounds();
            info.kink = []; info.kinkSize = []; info.onesided = [];
            for i = 1:nx
                h  = max(obj.relStep*abs(x0(i)), obj.absStep);
                xp = x0; xp(i) = xp(i) + h;
                xm = x0; xm(i) = xm(i) - h;
                fp = obj.f(xp, u0);
                fm = obj.f(xm, u0);
                sp = (fp - f0)/h;        % forward slope
                sm = (f0 - fm)/h;        % backward slope
                sc = (fp - fm)/(2*h);    % central slope
                % measure the gap against the size of the whole column, so
                % round-off in near-zero entries cannot masquerade as a kink
                colScale = max([abs(sp); abs(sm); 1e-12]);
                gap = max(abs(sp - sm))/colScale;
                if x0(i) + h > hi(i) - obj.railTol
                    A(:,i) = sm; info.onesided(end+1) = -i; %#ok<AGROW>
                elseif x0(i) - h < lo(i) + obj.railTol
                    A(:,i) = sp; info.onesided(end+1) = i;  %#ok<AGROW>
                else
                    switch branch
                        case 'forward',  A(:,i) = sp;
                        case 'backward', A(:,i) = sm;
                        otherwise,       A(:,i) = sc;
                    end
                end
                if gap > obj.kinkTol
                    info.kink(end+1)     = i;   %#ok<AGROW>
                    info.kinkSize(end+1) = gap; %#ok<AGROW>
                end
            end
            info.branch    = branch;
            info.railed    = obj.railedStates(x0, f0);
            info.structural = find(all(A == 0, 2));   % rows identically zero
            info.free      = setdiff((1:nx).', info.railed);
        end

        function B = jacobianU(obj, x0, u0)
            %JACOBIANU B = df/du by central differences.
            nu = numel(u0);
            B  = zeros(numel(x0), nu);
            for j = 1:nu
                h  = max(obj.relStep*abs(u0(j)), obj.absStep);
                up = u0; up(j) = up(j) + h;
                um = u0; um(j) = um(j) - h;
                B(:,j) = (obj.f(x0, up) - obj.f(x0, um))/(2*h);
            end
        end

        function [A, B, C, D, info] = linearize(obj, x0, u0, branch)
            %LINEARIZE Full state-space quadruple at (x0,u0).
            %   info.free lists the states that actually carry dynamics;
            %   the analysed system is A(free,free), B(free,:), C(:,free).
            %   branch is passed through to jacobianX.
            arguments
                obj
                x0 (:,1) double
                u0 (:,1) double
                branch (1,:) char = 'central'
            end
            nx = numel(x0); nu = numel(u0); ny = 12;
            [A, info] = obj.jacobianX(x0, u0, branch);
            B = obj.jacobianU(x0, u0);
            C = zeros(ny, nx); D = zeros(ny, nu);
            for i = 1:nx
                h  = max(obj.relStep*abs(x0(i)), obj.absStep);
                xp = x0; xp(i) = xp(i) + h;
                xm = x0; xm(i) = xm(i) - h;
                C(:,i) = (obj.g(xp, u0) - obj.g(xm, u0))/(2*h);
            end
            for j = 1:nu
                h  = max(obj.relStep*abs(u0(j)), obj.absStep);
                up = u0; up(j) = up(j) + h;
                um = u0; um(j) = um(j) - h;
                D(:,j) = (obj.g(x0, up) - obj.g(x0, um))/(2*h);
            end
            info.residual = obj.f(x0, u0);
        end

        function idx = railedStates(obj, x, xdot)
            %RAILEDSTATES Control states held on a limiter bound.
            %   A state on its LIMCHK/CHECK bound with a derivative
            %   pushing further out is not a dynamic degree of freedom:
            %   model.Simulator writes it back every step. Its
            %   "eigenvalue" would be an artefact, so it is excluded.
            [lo, hi] = linearization.Linearizer.stateBounds();
            idx = find((x >= hi - obj.railTol & xdot > 0) | ...
                       (x <= lo + obj.railTol & xdot < 0));
        end

        function [xeq, info] = trim(obj, x0, u0, maxIter, tol)
            %TRIM Projected damped Newton onto an equilibrium of f(.,u0).
            %   Same idea as model.Plant.trim in the Ray replication, plus
            %   an active set: states pinned on a limiter bound are held
            %   there and dropped from the residual, because the model's
            %   own limiter write-back holds them there too.
            arguments
                obj
                x0      (47,1) double
                u0      (3,1)  double
                maxIter (1,1)  double = 40
                tol     (1,1)  double = 1e-11
            end
            [lo, hi] = linearization.Linearizer.stateBounds();
            scale = max(abs(x0), 1);
            xeq   = min(max(x0, lo), hi);
            r     = obj.f(xeq, u0);
            act   = obj.railedStates(xeq, r);
            free  = setdiff((1:47).', act);
            n0    = norm(r(free)./scale(free));
            info.history = n0;
            it = 0;
            for it = 1:maxIter
                if n0 < tol, break; end
                A  = obj.jacobianX(xeq, u0);
                Af = A(free, free);
                if rcond(Af) < 1e-14
                    dxf = -lsqminnorm(Af, r(free));
                else
                    dxf = -(Af\r(free));
                end
                dx = zeros(47,1); dx(free) = dxf;
                lam = 1; accepted = false;
                xt = xeq; rt = r; free2 = free; act2 = act; nt = n0;
                for ls = 1:12 %#ok<NASGU>
                    xt    = min(max(xeq + lam*dx, lo), hi);
                    rt    = obj.f(xt, u0);
                    act2  = obj.railedStates(xt, rt);
                    free2 = setdiff((1:47).', act2);
                    nt    = norm(rt(free2)./scale(free2));
                    if nt < n0, accepted = true; break; end
                    lam = lam/2;
                end
                if ~accepted, break; end
                xeq = xt; r = rt; n0 = nt; free = free2; act = act2;
                info.history(end+1) = n0; %#ok<AGROW>
            end
            info.iterations = it;
            info.residual   = r;
            info.normScaled = n0;
            info.railed     = act;
            info.free       = free;
            [~, ord] = sort(abs(r./scale), 'descend');
            info.worstStates = ord(1:5);
        end
    end

    methods (Static)
        function [lo, hi] = stateBounds()
            %STATEBOUNDS Admissible box of every state, taken from the
            %   limiter write-back in model.ControlSystem.clampStates.
            %   Physical states (1-22, 47) are unbounded.
            sv = model.StateVector;
            lo = -inf(47,1); hi = inf(47,1);
            v15 = [sv.C3MD, sv.C5AR, sv.C5FL, sv.C3FN, sv.C2GR, ...
                   sv.C2FT, sv.C7FV, sv.C8DV, sv.C5RH, sv.C5SY, ...
                   sv.CARD, sv.CFLD, sv.CFND, sv.CGRD, sv.CFTD, ...
                   sv.CFWD, sv.CDWD, sv.CXGGD, sv.CSYD];
            lo(v15) = 1;  hi(v15) = 5;
            v55 = [sv.C3FV, sv.C3DV];
            lo(v55) = -5; hi(v55) = 5;
            lo(sv.C2TR) = -1; hi(sv.C2TR) = 1;
            v05 = [sv.C4TR, sv.CACVD];
            lo(v05) = 0;  hi(v05) = 5;
        end

        function n = inputNames()
            n = {'ldc', 'nelec', 'velec'};
        end

        function n = inputLabels()
            n = {'LDC demand [V]', 'grid speed n_{elec} [rad/s]', ...
                 'line voltage V_{elec} [V]'};
        end

        function n = outputNames()
            n = {'mwo', 'mwgn', 'psso', 'tsso', 'trho', 'pdrs', 'ntr', ...
                 'vdrw', 'vdew', 'wfw', 'wfl', 'war'};
        end

        function n = outputLabels()
            n = {'MW_{o} [MW]', 'MW_{gn} [MW]', 'P_{sso} [psia]', ...
                 'T_{sso} [\circR]', 'T_{rho} [\circR]', 'P_{drs} [psia]', ...
                 'N_{tr} [rad/s]', 'V_{drw} [ft^3]', 'V_{dew} [ft^3]', ...
                 'W_{fw} [lb/s]', 'W_{fl} [lb/s]', 'W_{ar} [lb/s]'};
        end

        function n = stateLabels()
            %STATELABELS TeX display labels (with units) in state order.
            n = {'N_{fp} [rad/s]', 'H_{hho} [Btu/lb]', 'H_{eco} [Btu/lb]', ...
                 'V_{drw} [ft^3]', 'R_{drs} [lb/ft^3]', 'N_{rp} [rad/s]', ...
                 'T_{wwm} [\circR]', 'R_{pso} [lb/ft^3]', 'H_{pso} [Btu/lb]', ...
                 'R_{sso} [lb/ft^3]', 'H_{sso} [Btu/lb]', 'R_{sco} [lb/ft^3]', ...
                 'R_{rho} [lb/ft^3]', 'H_{rho} [Btu/lb]', 'R_{cro} [lb/ft^3]', ...
                 'N_{tr} [rad/s]', 'N_{cp} [rad/s]', 'H_{lho} [Btu/lb]', ...
                 'V_{dew} [ft^3]', 'R_{des} [lb/ft^3]', 'N_{fd} [rad/s]', ...
                 'N_{id} [rad/s]', 'C_{3md}', 'C_{5ar}', 'C_{5fl}', 'C_{3fn}', ...
                 'C_{2gr}', 'C_{2ft}', 'C_{3fv}', 'C_{7fv}', 'C_{3dv}', ...
                 'C_{8dv}', 'C_{5rh}', 'C_{5sy}', 'C_{ard}', 'C_{fld}', ...
                 'C_{fnd}', 'C_{grd}', 'C_{ftd}', 'C_{fwd}', 'C_{dwd}', ...
                 'C_{xggd}', 'C_{syd}', 'C_{2tr}', 'C_{4tr}', 'C_{acvd}', ...
                 '\delta [rad]'};
        end
    end
end
