function R = run_eigenanalysis(levels, opts)
%RUN_EIGENANALYSIS Linearize the Usoro plant at each load level and analyse
%   its eigenvalues. This is the Usoro counterpart of test.test_eigenvalues
%   in the Ray (1976) replication.
%
%   R = linearization.run_eigenanalysis()          % 100, 77.5 and 50% load
%   R = linearization.run_eigenanalysis([100 50])
%   R = linearization.run_eigenanalysis(100, struct('plots', false))
%
%   For every level it
%     1. loads the operating state and the input vector u = [ldc;nelec;velec],
%     2. polishes it to an equilibrium (projected damped Newton),
%     3. builds A, B, C, D by central finite differences,
%     4. drops the states pinned on a controller limiter (they are held by
%        the limiter write-back, not by dynamics),
%     5. takes eig(A), sorts the modes slowest-first, attributes each mode
%        to states through participation factors, and runs the PBH
%        controllability/observability test on the slow ones.
%
%   R is a struct array with fields level, ldc, xeq, A, B, C, D, lambda,
%   modes, stats, free, railed, trim - and is also saved, together with
%   the figures, under out/linearization/.
%
%   Requires src on the path:  addpath src; linearization.run_eigenanalysis
%
%   Note: 77.5% and 50% need the trimmed operating points; run
%   src/tools/trim_operating_points.m once first.

arguments
    levels (1,:) double = linearization.OperatingPoints.levels()
    opts.plots (1,1) logical = true
    opts.save  (1,1) logical = true
    opts.nModes (1,1) double = 12
    opts.outDir (1,:) char = ''
end

par = model.Parameters();
lin = linearization.Linearizer(par);

od = opts.outDir;
if isempty(od)
    here = fileparts(mfilename('fullpath'));          % src/+linearization
    root = fileparts(fileparts(here));                % repo root
    od   = fullfile(root, 'out', 'linearization');
end
if (opts.save || opts.plots) && ~isfolder(od)
    mkdir(od);
end

fprintf('\n=== Usoro 47-state plant: linearization and eigenvalue analysis ===\n');
fprintf('inputs u = [%s]\n', strjoin(linearization.Linearizer.inputNames(), ', '));

keep = arrayfun(@linearization.OperatingPoints.available, levels);
if any(~keep)
    fprintf(['\nskipping %s%% load: trimmed operating point not found - ' ...
             'run src/tools/trim_operating_points.m once.\n'], ...
             mat2str(levels(~keep)));
    levels = levels(keep);
end
assert(~isempty(levels), 'linearization:run_eigenanalysis:noLevels', ...
    'No operating point available to analyse.');

R = struct('level', {}, 'ldc', {}, 'xeq', {}, 'A', {}, 'B', {}, 'C', {}, ...
           'D', {}, 'lambda', {}, 'modes', {}, 'stats', {}, 'free', {}, ...
           'railed', {}, 'trim', {}, 'hautus', {});
names = linearization.Linearizer.stateLabels();
rawNames = model.StateVector.names();

for k = 1:numel(levels)
    pct = levels(k);
    [x0, u0] = linearization.OperatingPoints.load(pct, par);

    fprintf('\n--- %g%% load (ldc = %.4f V) ---\n', pct, u0(1));
    r0 = lin.f(x0, u0);
    fprintf('  residual of the shipped state : ||xdot||_scaled = %.3e\n', ...
        norm(r0./max(abs(x0),1)));

    [xeq, tinfo] = lin.trim(x0, u0);
    fprintf('  after %d Newton steps          : ||xdot||_scaled = %.3e\n', ...
        tinfo.iterations, tinfo.normScaled);
    fprintf('  largest remaining residuals    :');
    for i = 1:3
        j = tinfo.worstStates(i);
        fprintf(' %s %.1e', rawNames{j}, tinfo.residual(j));
    end
    fprintf('\n');

    [A, B, C, D, info] = lin.linearize(xeq, u0);
    free = info.free; railed = info.railed;
    if ~isempty(railed)
        fprintf('  states held on a limiter rail  : %s (excluded, %d dynamic states left)\n', ...
            strjoin(rawNames(railed), ', '), numel(free));
    end
    if ~isempty(info.structural)
        fprintf('  states with an identically zero derivative row: %s\n', ...
            strjoin(rawNames(info.structural), ', '));
    end
    if ~isempty(info.kink)
        [~, ko] = sort(info.kinkSize, 'descend');
        fprintf('  one-sided slopes differ at     :');
        for i = ko(1:min(4, numel(ko)))
            fprintf(' %s (%.0f%%)', rawNames{info.kink(i)}, 100*info.kinkSize(i));
        end
        fprintf('\n');
    end

    Af = A(free, free); Bf = B(free, :); Cf = C(:, free);
    lam = eig(Af);
    M   = linearization.ModalAnalysis.modes(Af, names(free));
    st  = linearization.ModalAnalysis.classify(lam);

    fprintf('  verdict: %s  (%d RHP, %d marginal, %d LHP of %d modes)\n', ...
        st.verdict, st.nRHP, st.nMarginal, st.nLHP, numel(lam));
    fprintf('  slowest moving mode  Re = %+.5e 1/s  (tau = %.4g s)\n', ...
        st.slowestRe, 1/abs(st.slowestRe));
    fprintf('  largest |lambda|     = %.4g 1/s     stiffness ratio = %.4g : 1\n', ...
        st.maxAbs, st.stiffness);

    linearization.ModalAnalysis.print(M, sprintf('at %g%% load', pct), opts.nModes);

    % --- how much of this depends on which side of the cross-limit? ------
    Br = struct('branch', {}, 'nRHP', {}, 'maxRe', {}, 'maxAbs', {});
    for b = {'central', 'forward', 'backward'}
        Ab = lin.jacobianX(xeq, u0, b{1});
        lb = eig(Ab(free, free));
        Br(end+1) = struct('branch', b{1}, 'nRHP', sum(real(lb) > 1e-10), ...
            'maxRe', max(real(lb)), 'maxAbs', max(abs(lb))); %#ok<AGROW>
    end
    fprintf('\n  cross-limit branch sensitivity (max/min selects in the air-fuel loops)\n');
    for i = 1:numel(Br)
        fprintf('    %-9s : %d RHP, max Re = %+.4e\n', ...
            Br(i).branch, Br(i).nRHP, Br(i).maxRe);
    end
    if numel(unique([Br.nRHP])) > 1
        fprintf(['    -> the combustion loop sits exactly ON the cross-limit ' ...
                 'switching surface,\n       so its stability is ' ...
                 'direction-dependent. The modes below are not.\n']);
    end

    % --- what the RK4 integrator does to the slow modes -------------------
    Ts = 0.1;   % model.Simulator default
    zs = linearization.ModalAnalysis.rk4Amplification(lam, Ts);
    growC = real(lam) > 1e-10;
    dampD = abs(zs) < 1;
    both  = find(growC & dampD);
    if ~isempty(both)
        fprintf(['\n  modes that grow in continuous time but are damped by ' ...
                 'RK4 at Ts = %g s:\n'], Ts);
        for i = both(:).'
            fprintf('    lambda = %+.4e %+.4ei -> |R(Ts*lambda)| = %.6f per step\n', ...
                real(lam(i)), imag(lam(i)), abs(zs(i)));
        end
        fprintf(['    i.e. the simulated plant is quieter than the plant ' ...
                 'the simulator integrates.\n']);
    end

    % --- per-mode controllability / observability (PBH, scaled) ----------
    xs = max(abs(xeq(free)), 1);
    us = max(abs(u0), 1);
    ys = max(abs(lin.g(xeq, u0)), 1);
    [As, Bs, Cs] = linearization.ModalAnalysis.scaleSystem(Af, Bf, Cf, xs, us, ys);
    nSlow = min(opts.nModes, numel(lam));
    H = linearization.ModalAnalysis.hautus(As, Bs, Cs, [M(1:nSlow).lambda]);
    unc = find(~[H.controllable]); uno = find(~[H.observable]);
    fprintf('\n  PBH test on the %d slowest modes (scaled system):\n', nSlow);
    if isempty(unc)
        fprintf('    all controllable from u = [ldc, nelec, velec]\n');
    else
        fprintf('    NOT controllable: modes %s\n', mat2str(unc));
    end
    if isempty(uno)
        fprintf('    all observable in the 12 outputs\n');
    else
        fprintf('    NOT observable  : modes %s\n', mat2str(uno));
    end

    R(k).level  = pct;      R(k).ldc    = u0(1);
    R(k).xeq    = xeq;      R(k).u0     = u0;
    R(k).A      = A;        R(k).B      = B;
    R(k).C      = C;        R(k).D      = D;
    R(k).lambda = lam;      R(k).modes  = M;
    R(k).stats  = st;       R(k).free   = free;
    R(k).railed = railed;   R(k).trim   = tinfo;
    % the electromechanical mode: the one the shaft speed participates in
    iNtr = find(free == model.StateVector.NTR, 1);
    [~, iSw] = max(arrayfun(@(m) m.p(iNtr), M));
    swing = M(iSw).lambda;
    if imag(swing) < 0, swing = conj(swing); end

    R(k).hautus = H;        R(k).branches = Br;
    R(k).rk4    = zs;       R(k).info     = info;
    R(k).swing  = swing;    R(k).swingRK4 = abs( ...
        linearization.ModalAnalysis.rk4Amplification(swing, Ts));
end

fprintf('\n--- summary ---\n');
fprintf('%7s %7s %13s %13s %9s %10s %9s %10s %5s\n', 'load[%]', 'ldc[V]', ...
    'slowest Re', 'swing Re', 'swing Im', 'max|lam|', 'stiffness', ...
    'RK4 |R|', '#RHP');
for k = 1:numel(R)
    fprintf('%7g %7.4f %+13.5e %+13.5e %9.4f %10.4g %9.4g %10.6f %5d\n', ...
        R(k).level, R(k).ldc, R(k).stats.slowestRe, real(R(k).swing), ...
        imag(R(k).swing), R(k).stats.maxAbs, R(k).stats.stiffness, ...
        R(k).swingRK4, R(k).stats.nRHP);
end
fprintf(['(RK4 |R| is the per-step amplification the Ts = %g s integrator ' ...
         'applies to the swing pair)\n'], Ts);
fprintf(['\nReading the result: the swing equation carries no damping term ' ...
    '(thesis pp. 152-153),\nso the swing pair owes its real part entirely to ' ...
    'the governor loop it is closed\nthrough - and that real part comes out ' ...
    'slightly positive. RK4 at Ts = 0.1 s damps\nit faster than it grows, ' ...
    'which is why the simulated plant looks quiet; see the\nper-mode RK4 ' ...
    'amplification factors above.\n']);

if opts.plots
    linearization.plot_spectrum(R, od);
end
if opts.save
    f = fullfile(od, 'linear_models.mat');
    save(f, 'R', '-v7.3');
    fprintf('\nsaved %s\n', f);
end
end
