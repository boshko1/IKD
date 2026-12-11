function LandCoverApp()
%LANDCOVERAPP  Анализ на земното покритие от сателитни изображения
%   чрез клъстерен анализ (k-means).
%
%   Всеки пиксел е обект с 3 признака: цветът му в пространството Lab
%   (L - светлина, a - зелено/червено, b - синьо/жълто).
%   k-means групира пикселите по сходство на цвета. Всеки пиксел се
%   оцветява със средния цвят на своя клъстер и се изчислява какъв дял
%   (%) от изображението заема всеки клъстер (вода, растителност, град...).
%
%   Стартиране:  >> LandCoverApp
%   Изисква: Statistics and Machine Learning Toolbox (kmeans, silhouette)
%            и Image Processing Toolbox (rgb2lab, lab2rgb).

    % --- Данни, общи за всички функции в приложението ---
    img   = [];   % изображението (h x w x 3, стойности 0..1)
    X     = [];   % данните: n x 3, всеки ред е един пиксел [L a b]
    C     = [];   % центроиди (среден цвят на всеки клъстер, RGB), k x 3
    pct   = [];   % дял на всеки клъстер, %
    names = {};   % имена на клъстерите

    % --- Типичен цвят [R G B] на всеки вид покритие (за имената) ---
    REFNAMES = {'Вода'; 'Вода'; 'Растителност'; 'Поля'; 'Град'};
    REF = [0.30 0.38 0.60     % синьо (открито море)
           0.08 0.17 0.25     % тъмносиньо (езеро, крайбрежие)
           0.15 0.22 0.20     % тъмнозелено
           0.35 0.37 0.31     % сивозелено
           0.60 0.59 0.54];   % светлосиво (покриви, бетон)

    % --- Интерфейс ---
    fig  = uifigure('Name', 'Анализ на земно покритие (k-means)', ...
                    'Position', [100 100 1200 650]);
    main = uigridlayout(fig, [1 2]);
    main.ColumnWidth = {260, '1x'};

    left = uigridlayout(main, [7 1]);
    left.RowHeight = {35, 22, 30, 35, 35, '1x', 60};
    uibutton(left, 'Text', 'Зареди изображение...', 'ButtonPushedFcn', @(~, ~) loadImage());
    uilabel(left, 'Text', 'Брой клъстери k:');
    spK = uispinner(left, 'Limits', [2 10], 'Value', 4);
    % бутоните са неактивни, докато не се зареди изображение
    btnRun   = uibutton(left, 'Text', 'Сегментирай (k-means)', 'Enable', 'off', ...
                        'ButtonPushedFcn', @(~, ~) runKMeans());
    btnElbow = uibutton(left, 'Text', 'Метод на лакътя', 'Enable', 'off', ...
                        'ButtonPushedFcn', @(~, ~) elbow());
    tbl  = uitable(left, 'ColumnName', {'Име (редактира се)', 'Дял, %'}, ...
                   'ColumnEditable', [true false], 'ColumnWidth', {'1x', 60}, ...
                   'CellEditCallback', @(~, e) renameCluster(e));
    info = uitextarea(left, 'Editable', 'off');

    right  = uigridlayout(main, [2 2]);
    axOrig = uiaxes(right);
    axSeg  = uiaxes(right);
    axBar  = uiaxes(right);
    axBar.Layout.Row = 2;
    axBar.Layout.Column = [1 2];

    % --- 1. Зареждане на изображение ---
    function loadImage()
        [f, p] = uigetfile({'*.jpg;*.jpeg;*.png'}, 'Изберете сателитно изображение');
        figure(fig);
        if isequal(f, 0)
            return;
        end
        A = imread(fullfile(p, f));

        % Намаляване до най-много 400 px по по-дългата страна
        % (взема се всеки s-ти ред и стълб) -> по-бърз анализ
        s = ceil(max(size(A, 1), size(A, 2)) / 400);
        A = A(1:s:end, 1:s:end, 1:3);

        img = double(A) / 255;        % стойности 0..255 -> 0..1
        X   = reshape(rgb2lab(img), [], 3);   % всеки пиксел става ред [L a b]

        image(axOrig, img);  axis(axOrig, 'image', 'off');
        title(axOrig, 'Оригинално изображение');
        cla(axSeg, 'reset');  cla(axBar, 'reset');  tbl.Data = {};
        info.Value = sprintf('%s: %d x %d = %d пиксела', f, size(img, 2), size(img, 1), size(X, 1));
        btnRun.Enable = 'on';  btnElbow.Enable = 'on';
    end

    % --- 2. Клъстеризация с k-means ---
    function runKMeans()
        k = spK.Value;
        rng(42);   % фиксирано начало -> еднакъв резултат при всяко пускане
        [idx, C, sumd] = kmeans(X, k, 'Replicates', 3, 'MaxIter', 300);
        C = min(max(lab2rgb(C), 0), 1);   % центроидите обратно в RGB (за показване)

        % Сегментирано изображение: всеки пиксел получава цвета на центроида си
        seg = reshape(C(idx, :), size(img));
        image(axSeg, seg);  axis(axSeg, 'image', 'off');
        title(axSeg, sprintf('Сегментирано изображение (k = %d)', k));

        % Дял на всеки клъстер
        pct   = accumarray(idx, 1) / numel(idx) * 100;

        % Име = най-близкият типичен цвят до центроида (редактира се в таблицата)
        [~, r] = min(pdist2(C, REF), [], 2);
        names  = REFNAMES(r);
        tbl.Data = [names, num2cell(round(pct, 1))];
        showBars();
        info.Value = sprintf('WCSS: %.1f', sum(sumd));
    end

    % --- 3. Метод на лакътя: WCSS и силует за k = 1..8 ---
    function elbow()
        rng(42);
        Xs = X(randperm(size(X, 1), min(5000, size(X, 1))), :);   % случайна извадка
        m  = min(2000, size(Xs, 1));    % силуетът е бавен (n^2) -> още по-малка извадка
        W = zeros(1, 8);  S = nan(1, 8);
        for k = 1:8
            [id, ~, sd] = kmeans(Xs, k, 'Replicates', 3, 'MaxIter', 300);
            W(k) = sum(sd);
            if k > 1
                S(k) = mean(silhouette(Xs(1:m, :), id(1:m), 'Euclidean'));
            end
        end
        figure('Name', 'Метод на лакътя');
        subplot(1, 2, 1);  plot(1:8, W, '-o');  grid on;
        xlabel('k');  ylabel('WCSS');  title('Метод на лакътя');
        subplot(1, 2, 2);  plot(2:8, S(2:8), '-o');  grid on;
        xlabel('k');  ylabel('Среден силует');  title('Силуетен коефициент');
    end

    % --- Графика с дяловете (в цвета на всеки клъстер) ---
    function showBars()
        b = bar(axBar, pct, 'FaceColor', 'flat');
        b.CData = C;
        axBar.XTick = 1:numel(pct);
        axBar.XTickLabel = names;
        ylabel(axBar, '% от изображението');
        title(axBar, 'Дял на клъстерите');
    end

    % --- Потребителят дава име на клъстер в таблицата ---
    function renameCluster(e)
        names{e.Indices(1)} = char(e.NewData);
        showBars();
    end
end
