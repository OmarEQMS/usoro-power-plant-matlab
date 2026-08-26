function plot_spectrum(R, od)
%PLOT_SPECTRUM Figures for a linearization.run_eigenanalysis result.
%   linearization.plot_spectrum(R)       % show only
%   linearization.plot_spectrum(R, od)   % also export PNGs into od
%
%   Produces
%     eigenvalue_map.png        - full spectrum + zoom on the slow modes
%     eigenvalues_vs_load.png   - slowest Re and max |lambda| vs load
%     participation.png         - participation heat map of the slow modes
%
%   The layout follows test.test_eigenvalues in the Ray replication so the
%   two plants can be read side by side.

arguments
    R  struct
    od (1,:) char = ''
end

col = lines(max(numel(R), 3));
doExport = ~isempty(od);

% ---------------------------------------------------------------- map ----
fig = figure('Position', [50 50 1500 470], 'Name', 'Eigenvalue map');

subplot(1,3,1); hold on; grid on
for k = 1:numel(R)
    plot(real(R(k).lambda), imag(R(k).lambda), 'x', 'Color', col(k,:), ...
        'MarkerSize', 8, 'LineWidth', 1.2, ...
        'DisplayName', sprintf('%g %%', R(k).level));
end
xline(0, 'k-', 'HandleVisibility', 'off');
xlabel('Re \lambda [1/s]'); ylabel('Im \lambda [rad/s]');
title('Closed-loop spectrum (all modes)');
legend('Location', 'northwest');

subplot(1,3,2); hold on; grid on
for k = 1:numel(R)
    l = R(k).lambda;
    plot(real(l), imag(l), 'o', 'Color', col(k,:), 'MarkerSize', 7, ...
        'LineWidth', 1.2, 'DisplayName', sprintf('%g %%', R(k).level));
end
xline(0, 'k-', 'LineWidth', 1.2, 'HandleVisibility', 'off');
xlim([-0.02 0.02]); ylim([-0.02 0.02]);
xlabel('Re \lambda [1/s]'); ylabel('Im \lambda [rad/s]');
title({'Zoom near the origin', '(slow boiler / feedwater modes)'});
legend('Location', 'northwest');

subplot(1,3,3); hold on; grid on
for k = 1:numel(R)
    l = R(k).lambda;
    sel = imag(l) > 1;                       % the swing pair, upper half
    plot(real(l(sel)), imag(l(sel)), 'p', 'Color', col(k,:), ...
        'MarkerSize', 13, 'LineWidth', 1.4, 'MarkerFaceColor', col(k,:), ...
        'DisplayName', sprintf('%g %%', R(k).level));
end
xline(0, 'k-', 'LineWidth', 1.2, 'HandleVisibility', 'off');
xlabel('Re \lambda [1/s]'); ylabel('Im \lambda [rad/s]');
title({'Turbine-generator swing pair', 'undamped by construction, pushed right by the governor'});
legend('Location', 'northwest');
exportIf(fig, od, 'eigenvalue_map.png', doExport);

% ----------------------------------------------------------- vs load ----
if numel(R) > 1
    lv    = [R.level];
    slow  = arrayfun(@(r) r.stats.slowestRe, R);
    big   = arrayfun(@(r) r.stats.maxAbs,   R);
    stiff = arrayfun(@(r) r.stats.stiffness, R);
    [lv, ord] = sort(lv); slow = slow(ord); big = big(ord); stiff = stiff(ord);

    fig = figure('Position', [50 50 1300 420], 'Name', 'Eigenvalues vs load');
    subplot(1,3,1); grid on
    plot(lv, slow, 'bo-', 'LineWidth', 1.2); yline(0, 'k-');
    xlabel('load [%]'); ylabel('slowest damped Re \lambda [1/s]');
    title('Critical (slowest) mode vs load');
    subplot(1,3,2); grid on
    plot(lv, big, 'ro-', 'LineWidth', 1.2);
    xlabel('load [%]'); ylabel('max |\lambda| [1/s]');
    title('Fastest mode vs load');
    subplot(1,3,3); grid on
    semilogy(lv, stiff, 'ko-', 'LineWidth', 1.2);
    xlabel('load [%]'); ylabel('|\lambda|_{max} / |Re \lambda|_{min}');
    title('Stiffness ratio vs load');
    exportIf(fig, od, 'eigenvalues_vs_load.png', doExport);
end

% ----------------------------------------------------- participation ----
nShow = 10;
fig = figure('Position', [50 50 500*numel(R) 620], 'Name', 'Participation factors');
allNames = linearization.Linearizer.stateLabels();
for k = 1:numel(R)
    M   = R(k).modes;
    n   = min(nShow, numel(M));
    P   = [M(1:n).p];                       % states x modes
    nm  = allNames(R(k).free);
    keep = find(max(P, [], 2) > 0.05);      % states that matter somewhere
    if isempty(keep), keep = (1:size(P,1)).'; end
    subplot(1, numel(R), k);
    imagesc(P(keep, :)); colormap(flipud(gray)); clim([0 1]);
    set(gca, 'YTick', 1:numel(keep), 'YTickLabel', nm(keep), ...
             'XTick', 1:n, 'TickLabelInterpreter', 'tex');
    xlabel('mode # (slowest first)');
    title(sprintf('%g %% load', R(k).level));
    if k == numel(R), colorbar; end
end
sgtitle('Participation factors of the slowest modes');
exportIf(fig, od, 'participation.png', doExport);
end

function exportIf(fig, od, name, doExport)
if doExport
    exportgraphics(fig, fullfile(od, name), 'Resolution', 120);
end
end
