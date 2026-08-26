classdef ModalAnalysis
%MODALANALYSIS Eigenstructure tools for a linearized operating point.
%   Given A (and optionally B, C) of a trimmed operating point this class
%   answers the three questions the Ray replication asks of its 40x40 A:
%
%     * which modes are unstable / marginal / dominant?              -> classify
%     * which physical state does a mode live in?                    -> participation
%     * can the inputs move it and can the outputs see it?           -> hautus
%
%   Participation factors (Perez-Arriaga, Verghese & Schweppe, 1982)
%       p_ki = v_ki * w_ki  with  A*v_k = lam_k*v_k,  w_k'*A = lam_k*w_k'
%   are the dimensionless, scaling-invariant version of the eigenvector
%   association Ray's thesis App. H did by hand: p_ki measures how much
%   state i participates in mode k. They replace Ray's "freeze the state
%   and re-run QR" elimination test - which is also available here, as
%   linearization.elimination_test.

    methods (Static)
        function M = modes(A, names)
            %MODES Eigen-decomposition sorted slowest-first (by |Re|).
            %   M is a struct array, one entry per eigenvalue, with fields
            %   lambda, re, im, freqHz, tauSec, zeta, damped, top (the
            %   three highest-participation states) and p (participation
            %   over all states).
            arguments
                A     double
                names cell = linearization.Linearizer.stateLabels()
            end
            [V, Lam, W] = eig(A, 'vector');   % A*V = V*L, W'*A = L*W'
            lam = Lam;
            P = linearization.ModalAnalysis.participationMatrix(V, W);
            [~, ord] = sort(abs(real(lam)), 'ascend');
            M = struct('lambda', {}, 're', {}, 'im', {}, 'freqHz', {}, ...
                       'tauSec', {}, 'zeta', {}, 'top', {}, 'topIdx', {}, ...
                       'p', {});
            for j = 1:numel(ord)
                k = ord(j);
                l = lam(k);
                p = P(:, k);
                [pv, pi_] = sort(p, 'descend');
                nTop = min(3, numel(pv));
                M(j).lambda = l;
                M(j).re     = real(l);
                M(j).im     = imag(l);
                M(j).freqHz = abs(imag(l))/(2*pi);
                if abs(real(l)) < realmin
                    M(j).tauSec = Inf;    % structurally frozen state
                else
                    M(j).tauSec = 1/abs(real(l));
                end
                if abs(l) > 0
                    M(j).zeta = -real(l)/abs(l);
                else
                    M(j).zeta = NaN;
                end
                M(j).topIdx = pi_(1:nTop);
                M(j).top    = names(pi_(1:nTop));
                M(j).p      = p;
            end
        end

        function P = participationMatrix(V, W)
            %PARTICIPATIONMATRIX Normalized |p_ki| with columns summing to 1.
            %   V: right eigenvectors, W: left eigenvectors (as returned by
            %   [V,~,W] = eig(A,'vector')). Rows are states, columns modes.
            P = abs(V .* conj(W));
            s = sum(P, 1);
            s(s == 0) = 1;
            P = P ./ s;
        end

        function s = classify(lam, tol)
            %CLASSIFY Stability verdict for a spectrum.
            %   tol: |Re(lam)| below this counts as marginal (default
            %   1e-8, tight enough that only structurally undamped modes
            %   such as the turbine-generator swing pair land there).
            arguments
                lam double
                tol (1,1) double = 1e-8
            end
            re = real(lam);
            s.nRHP     = sum(re >  tol);
            s.nMarginal= sum(abs(re) <= tol);
            s.nLHP     = sum(re < -tol);
            reFilt = re(abs(re) > tol);   % ignore structurally undamped modes
            if isempty(reFilt)
                s.slowestRe = 0;
            else
                [~, iSlow]  = min(abs(reFilt));
                s.slowestRe = reFilt(iSlow);
            end
            s.maxRe    = max(re);
            s.maxAbs   = max(abs(lam));
            s.minAbsRe = min(abs(re));
            s.stiffness= s.maxAbs/max(abs(s.slowestRe), realmin);
            if s.nRHP > 0
                s.verdict = 'unstable';
            elseif s.nMarginal > 0
                s.verdict = 'marginally stable';
            else
                s.verdict = 'stable';
            end
        end

        function r = hautus(A, B, C, lam, tol)
            %HAUTUS Per-mode controllability / observability (PBH test).
            %   For each eigenvalue: the smallest singular value of
            %   [A-lam*I, B] (controllability) and [A-lam*I; C]
            %   (observability), normalized by the largest, so a value
            %   near 0 means the mode is (numerically) uncontrollable /
            %   unobservable. No Control System Toolbox needed.
            arguments
                A double
                B double
                C double
                lam double
                tol (1,1) double = 1e-9
            end
            n = size(A, 1);
            r = struct('lambda', num2cell(lam(:)), 'ctrb', [], 'obsv', []);
            for k = 1:numel(lam)
                Mc = [A - lam(k)*eye(n), B];
                Mo = [A - lam(k)*eye(n); C];
                sc = svd(Mc); so = svd(Mo);
                r(k).ctrb = sc(end)/max(sc(1), realmin);
                r(k).obsv = so(end)/max(so(1), realmin);
                r(k).controllable = r(k).ctrb > tol;
                r(k).observable   = r(k).obsv > tol;
            end
        end

        function [As, Bs, Cs] = scaleSystem(A, B, C, xs, us, ys)
            %SCALESYSTEM Diagonal (units-removing) similarity transform.
            %   With T = diag(xs), As = T\A*T, Bs = T\B*diag(us),
            %   Cs = diag(ys)\C*T. Eigenvalues and participation factors
            %   are invariant under it; singular-value tests such as
            %   hautus are not, and are meaningless without it when the
            %   states range over 1e-3 ... 1e4 in physical units.
            xs = max(abs(xs(:)), eps);
            us = max(abs(us(:)), eps);
            ys = max(abs(ys(:)), eps);
            As = (A .* xs.') ./ xs;
            Bs = (B .* us.') ./ xs;
            Cs = (C .* xs.') ./ ys;
        end

        function z = rk4Amplification(lam, Ts)
            %RK4AMPLIFICATION Per-step growth factor of classic RK4.
            %   z = R(Ts*lam) with R(w) = 1 + w + w^2/2 + w^3/6 + w^4/24,
            %   the amplification factor model.Simulator actually applies
            %   at Ts = 0.1 s. |z| < 1 means a continuous-time mode that
            %   grows is *damped by the integrator*: the simulated plant
            %   then looks quieter than the model it integrates.
            w = Ts*lam;
            z = 1 + w + w.^2/2 + w.^3/6 + w.^4/24;
        end

        function T = table(M, nMax)
            %TABLE Readable mode table (slowest first) as a MATLAB table.
            arguments
                M struct
                nMax (1,1) double = numel(M)
            end
            n = min(nMax, numel(M));
            Re = zeros(n,1); Im = zeros(n,1); Tau = zeros(n,1);
            Fhz = zeros(n,1); Z = zeros(n,1); Top = strings(n,1);
            for k = 1:n
                Re(k) = M(k).re; Im(k) = M(k).im;
                Tau(k) = M(k).tauSec; Fhz(k) = M(k).freqHz;
                Z(k) = M(k).zeta;
                Top(k) = string(strjoin(M(k).top, ', '));
            end
            T = table((1:n).', Re, Im, Fhz, Tau, Z, Top, ...
                'VariableNames', {'mode','Re','Im','f_Hz','tau_s','zeta', ...
                                  'dominant_states'});
        end

        function print(M, label, nMax)
            %PRINT Console dump of the slowest nMax modes.
            arguments
                M struct
                label (1,:) char = ''
                nMax (1,1) double = 12
            end
            n = min(nMax, numel(M));
            fprintf('\n  slowest %d modes %s\n', n, label);
            fprintf('  %-4s %13s %13s %10s %11s %8s  %s\n', ...
                '#', 'Re [1/s]', 'Im [rad/s]', 'f [Hz]', 'tau [s]', 'zeta', ...
                'dominant states');
            for k = 1:n
                fprintf('  %-4d %+13.5e %+13.5e %10.4f %11.3g %8.3f  %s\n', ...
                    k, M(k).re, M(k).im, M(k).freqHz, M(k).tauSec, ...
                    M(k).zeta, strjoin(M(k).top, ', '));
            end
        end
    end
end
