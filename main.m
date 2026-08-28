% CAE-実験 相関チェッカー

% 概要：
%  ギアボックス内オイル挙動について，
% ・高速度カメラによる試験画像
% ・CAE（Particleworks 等）による粒子数密度分布画像
% の二つを同一視野・同一座標系に揃え，オイルの存在領域／分布形状の一致度を定量評価する．
% 想定環境：
%   - MATLAB R2024b 以降
%   - Image Processing Toolbox（必須）
%       使用関数：imresize, im2single, cpselect, imref2d, imwarp, rgb2lab
%   - Computer Vision Toolbox は本ファイルでは不要（該当する関数の使用なし）
% 作成者　：三觜 康弘（InovaLigo合同会社）
% 作成日　：2025-11-10
% © 2025 InovaLigo合同会社．許可なき転載・再配布を禁ず．
% 変更履歴は git の履歴を参照（git log / git blame）．本ヘッダは現時点の状態のみを記載する．

%% 初期設定
% ワークスペース/ figureウィンドウ/ コマンドウィンドウの初期化

clear;clc;close all;

%% 設定
% 条件を振るときは，このセクションだけを編集する．
% 以降のコードに数値を直接書かないこと（どの数値で出た結果か追えなくなるため）．

% --- 入力動画 ---
cfg.mov.obs = "D:\InovaLigo\BusinessCases\2025\6.武蔵精密工業\fromCustomer\movs\実測_正面.MP4";
cfg.mov.sim = "D:\InovaLigo\BusinessCases\2025\6.武蔵精密工業\fromCustomer\movs\CAE_正面.mp4";

% --- 時刻 ---
cfg.t.obsOffset = 3.2;    % 試験動画の駆動開始遅れ [s]（実測 = CAE + この値）
cfg.t.list      = 1:7;    % 時系列評価する時刻 [s]（CAE基準）

% --- 位置合わせ（LWM変換）---
cfg.warp.k = 18;          % 局所重み付き平均に使う近傍点数
cfg.flag.HardCode_AdjImgPoint_t0 = false;  % true: cpselect で対応点を取り直す

% --- 評価領域 ---
% false にすると毎回マウスで矩形を描くことになり，実行ごとに領域が変わって
% 数値が比較できなくなる．実行間で比較する場合は必ず true のままにすること．
cfg.flag.HardCode_ExtractArea = true;      % true: 下の座標を使う / false: 画面上で矩形選択
cfg.roi.extractArea = [493, 243, 1072, 730];  % [x, y, width, height]

% --- 実測オイル判定（試験画像）---
cfg.obsOil.thRed = 0.4;   % 相対的な赤さのしきい値（Lab の a* を正規化した値）
cfg.obsOil.thSat = 0.5;   % 彩度のしきい値（これ以下はグレーとして除去）

% --- CAEオイル判定（計算画像）---
cfg.simOil.thColor = 40;  % jetカラーマップからの Lab 色差しきい値（これ以上離れたら非オイル）
cfg.simOil.densMax = 60;  % 粒子数密度のフルスケール（CAE側のカラーバー上限と一致させること）

% --- 実行の識別と閾値の固定 ---
% tag は記録ファイル名に入る．条件を変えるたびに必ず書き換えること．
cfg.tag = 'run01';

% bestThFixed が空なら時刻0でsweepして閾値を決める（従来動作）．
% 数値を入れるとsweepせずその値を使う．条件間で同一閾値の比較をするとき用．
cfg.sweep.bestThFixed = [];

% --- 表示制御（数値には影響しない．検証で繰り返し回すときは false）---
cfg.show.figs    = true;  % 途中経過のfigureを表示するか（時系列ループで1周8枚出る）
cfg.show.overlay = true;  % オーバーレイのアニメーション（1回あたり約11秒×3箇所）

% グラフ設定

gset.fontN  = 'Meiryo UI'; % font name
gset.fontS  = 15;                % font size
gset.linwid = 1.5;               % line width

% 動画フルパス
% 以降のコードとの互換のため cfg から展開する

movfil.full.info = {'Full path of the movie file'};
movfil.full.obs  = cfg.mov.obs;
movfil.full.sim  = cfg.mov.sim;

flag = cfg.flag;

% 途中経過figureの表示可否を一括で切り替える（最後に必ず 'on' に戻すこと）
if cfg.show.figs
    set(0,'DefaultFigureVisible','on');
else
    set(0,'DefaultFigureVisible','off');
end

%% 試験動画レンズ歪み補正
% 時刻0の画像抽出 (グレースケース)

im.obs_t0_uint8 = getFrameGray(movfil.full.obs, 0.0);
im.sim_t0_uint8 = getFrameGray(movfil.full.sim, 0.0);

% 画像を単精度に変換
% 後々の処理をスムーズにするため

im.obs_t0 = im2single(im.obs_t0_uint8);
im.sim_t0 = im2single(im.sim_t0_uint8);

% 画像表示

imcompare_sp121(im.obs_t0, im.sim_t0, {'計測画像'}, {'計算画像'}, gset);

% Note:
% 計測画像は中心投影でカメラの歪み有り．計算画像は正射投影でカメラの歪み無し．
% 両者を比較してオイルの分布を比較するには，投影方法を一致させる必要がある．
% 一般的に正射投影->中心投影の難易度が高いため，ここでは中心投影(試験)->正射投影(計算)の変換とする．

% オリジナル画像比較

if cfg.show.overlay
imgoveray(im.sim_t0, im.obs_t0, 1000);
end

% Note:
% オリジナル画像は試験画像と計算画像で，大きさ，視点，歪みの状況等が大きく異なる．

% 画像サイズの調整
% 計算画像サイズを試験画像サイズに合わせる

if ~isequal(size(im.obs_t0),size(im.sim_t0))
im.sim_t0 = imresize(im.sim_t0,size(im.obs_t0));
end


%% 対応点設定
% 二つの画像の対応する点を設定．後の処理で，対応する点が近付く処理を実施．

corrPoint = SetAdjImgPoint(flag, im);

% 2 次元局所重み付き平均幾何学的変換

% 局所重み付き平均の計算に使用する点の数
k = cfg.warp.k;

% 局所重み付き平均変換
tform = images.geotrans.LocalWeightedMeanTransformation2D(corrPoint.obs, corrPoint.sim, k);

% 誤差確認

warperrcheck(tform, corrPoint, gset);

% 試験画像の歪み補正処理

Rfix           = imref2d(size(im.sim_t0)); % ワールド座標系における空間位置との関係 (出力座標系 = 計算画像)
im.obs_warp_t0 = imwarp(im.obs_t0, tform, 'OutputView', Rfix);

% /* ↑ 選択点数が少ない場合に警告が生じることがあります．結果を見ながらご調整ください．*/


[im.sim_extract_t0, im.obs_extract_warp_t0, im.extract.pos] = imextract(im.sim_t0, im.obs_warp_t0, gset, flag, cfg.roi.extractArea);


% 試験画像の歪み補正処理-前後比較

if cfg.show.overlay
imgoveray(im.sim_extract_t0, im.obs_extract_warp_t0, 1000);
end

% Note:
% 補正後の試験画像は計算画像と良い一致を示す

%% オイル領域抽出(試験画像)
% 時刻0の画像抽出 (カラー)

im.obs_color_t0_uint8 = getFrameColor(movfil.full.obs, 0.0);
im.sim_color_t0_uint8 = getFrameColor(movfil.full.sim, 0.0);

% 画像を単精度に変換
% 後々の処理をスムーズにするため

im.obs_color_t0 = im2single(im.obs_color_t0_uint8);
im.sim_color_t0 = im2single(im.sim_color_t0_uint8);

% 画像表示

imcompare_sp121(im.obs_color_t0, im.sim_color_t0, {'計測画像'}, {'計算画像'}, gset);


% 歪み補正

im.obs_color_warp_t0 = imwarp(im.obs_color_t0, tform, 'OutputView', Rfix); 

% 評価領域抽出

im.obs_color_extract_t0 = imcrop(im.obs_color_warp_t0, im.extract.pos);
im.sim_color_extract_t0 = imcrop(im.sim_color_t0, im.extract.pos);

% 画像表示

imcompare_sp121(im.obs_color_extract_t0, im.sim_color_extract_t0, {'試験画像-補正'}, {'計算画像'}, gset);

% 試験画像の歪み補正処理-前後比較

if cfg.show.overlay
imgoveray(im.obs_color_extract_t0, im.sim_color_extract_t0, 1000);
end


% 赤色分布把握
% Lab に変換して「赤さ」を取り出す *)Lab色空間は赤を捉えやすい

aNred = redhistcheck(im.obs_color_extract_t0, gset);


% 赤色領域取得

maskRed = getredarea(im.obs_color_extract_t0, aNred, cfg.obsOil.thRed);


% グレー分布把握

S = grayhistcheck(im.obs_color_extract_t0, gset);


% グレー領域除去
% 彩度が低いグレーが強いところは削る

maskStrong_graycut = removegrayarea(maskRed, S, im.obs_color_extract_t0, cfg.obsOil.thSat);


% 最終マスク統合

maskOil1 = maskStrong_graycut;

% 検算値：実測マスクの画素数．実測動画が同じなら条件間で一致するはず．
rec.maskOilN_t0 = nnz(maskOil1);

% 人間は「この形状の奥にはオイルだまりがあるはず」，「他のフレームではここに油があった」という知識で補完して 油があるように感じているだけで，
% 単一フレームの RGB 値だけ渡されたアルゴリズムからすると，「ただの暗い金属 or 影」にしか見えなくてもおかしくない．
% 暗部が取れない＝アルゴリズムの質が悪い ではなく，「観測情報だけでは識別不能なケース」と判断する必要がある．

%% オイル領域抽出(計算画像)
% 計算画像からオイル領域と粒子数密度を抽出

[dens_sim] = extractSimOilArea(im.sim_color_extract_t0, cfg.simOil.thColor, cfg.simOil.densMax);


%% 粒子密度数Sweep
% IoU or F1を最大化する閾値の導出
% {IoU, F1}：実験マスクとCAEマスクの一致度指標．大きいほど二つの画像の一致度が高いといえる．

% 試験画像：オイルの濃度が薄い領域でオイルを判別し難い
% 計算画像：ほぼ全ての粒子を判別可能．
% オイルの形状比較を行う場合，オイルの密度とは関係なく，オイルが存在すると判定された領域は"形状の一部"として扱われる．
% ➡ 計算画像において，粒子数密度の小さい領域(オイルが少ない領域)は"オイルが存在しない"ものとして扱い，試験画像との比較を行いやすくする．
% [方針]
% 計算画像において，オイル粒子数密度に閾値を設けて，閾値以下の密度の領域にはオイルは存在しないものとする．
% 当該閾値をsweepさせて計算画像と試験画像を比較し，IoU or F1が最大化する閾値を探す．
% [各指標の意味]


if isempty(cfg.sweep.bestThFixed)
    [~, ~, bestTh] = BVSweep(maskOil1, dens_sim, gset, [1500 700], 0, []);
else
    bestTh = cfg.sweep.bestThFixed;
    [~, ~, bestTh] = BVSweep(maskOil1, dens_sim, gset, [1500 700], 1, bestTh);
    fprintf('*** 閾値を固定値 %.4f で実行 ***\n', bestTh);
end


%% IoUの時系列変化
% ここまでは時刻0におけるIoU/F1を算出．
% 時刻を変えて同様の処理を行い，時系列のIoUを算出する．

TimeArr = cfg.t.list;
IoUall = zeros(1,1);
F1all  = zeros(1,1);
for n = 1:length(TimeArr)

% 時刻0の画像抽出 (カラー)

im.obs_color_t_uint8 = getFrameColor(movfil.full.obs, TimeArr(n)+cfg.t.obsOffset); % 試験動画は駆動開始が遅れる
im.sim_color_t_uint8 = getFrameColor(movfil.full.sim, TimeArr(n));

% 画像を単精度に変換
% 後々の処理をスムーズにするため

im.obs_color_t = im2single(im.obs_color_t_uint8);
im.sim_color_t = im2single(im.sim_color_t_uint8);

% 画像表示

imcompare_sp121(im.obs_color_t, im.sim_color_t, {'計測画像'}, {'計算画像'}, gset);

% 歪み補正

im.obs_color_warp_t = imwarp(im.obs_color_t, tform, 'OutputView', Rfix); 

% 評価領域抽出

im.obs_color_extract_t = imcrop(im.obs_color_warp_t, im.extract.pos);
im.sim_color_extract_t = imcrop(im.sim_color_t, im.extract.pos);

% 画像表示

% imcompare_sp121(im.obs_color_extract_t, im.sim_color_extract_t, {'試験画像-補正'}, {'計算画像'}, gset);

% 試験画像の歪み補正処理-前後比較

% imgoveray(im.obs_color_extract_t, im.sim_color_extract_t, 1000);

% 赤色分布把握
% Lab に変換して「赤さ」を取り出す *)Lab色空間は赤を捉えやすい

aNred = redhistcheck(im.obs_color_extract_t, gset);

% 赤色領域取得

maskRed = getredarea(im.obs_color_extract_t, aNred, cfg.obsOil.thRed);

% グレー分布把握

S = grayhistcheck(im.obs_color_extract_t, gset);

% グレー領域除去
% 彩度が低いグレーが強いところは削る

maskStrong_graycut = removegrayarea(maskRed, S, im.obs_color_extract_t, cfg.obsOil.thSat);

% 最終マスク統合

maskOil1 = maskStrong_graycut;

% 計算画像からオイル領域と粒子数密度を抽出

rec.maskOilN(n) = nnz(maskOil1);   % 検算値（時系列）

[dens_sim] = extractSimOilArea(im.sim_color_extract_t, cfg.simOil.thColor, cfg.simOil.densMax);

[IoU_best, F1_best, ~] = BVSweep(maskOil1, dens_sim, gset, [1500 700], 1, bestTh);
IoUall(n) = IoU_best;
F1all(n) = F1_best;

% 非表示モードでは figure が溜まり続けるので毎周破棄する
if ~cfg.show.figs
    close all;
end
end


% 最終結果は表示設定によらず必ず出す
set(0,'DefaultFigureVisible','on');

f = figure;
f.Position(3) = 1000;
subplot(1,2,1)
plot(TimeArr, IoUall,'linewidth',gset.linwid);
grid on;
xlabel('Time [s]','fontname',gset.fontN,'fontsize',gset.fontS);
ylabel('IoU [%]','fontname',gset.fontN,'fontsize',gset.fontS);
set(gca,'fontname',gset.fontN,'fontsize',gset.fontS,'linewidth',gset.linwid);

subplot(1,2,2)
plot(TimeArr, F1all,'linewidth',gset.linwid);
grid on;
xlabel('Time [s]','fontname',gset.fontN,'fontsize',gset.fontS);
ylabel('F1 [-]','fontname',gset.fontN,'fontsize',gset.fontS);
set(gca,'fontname',gset.fontN,'fontsize',gset.fontS,'linewidth',gset.linwid);




%% 実行記録の保存
% 条件と結果を1ファイルにまとめて残す．
% MATLABの無いPCでも中身を読めるようにJSONも併記する．
% ★マウスでROIを選んだ場合も im.extract.pos が残るので，条件が復元できる．

rec.tag         = cfg.tag;
rec.cfg         = cfg;
rec.extractPos  = im.extract.pos;                 % 実際に切り出した領域 [x y w h]
rec.corrN       = size(corrPoint.sim,1);          % 対応点数
rec.corrSimHull = [min(corrPoint.sim(:,1)) max(corrPoint.sim(:,1)) ...
                   min(corrPoint.sim(:,2)) max(corrPoint.sim(:,2))];  % 対応点の分布範囲
rec.imSize      = size(im.sim_t0);
rec.bestTh      = bestTh;
rec.TimeArr     = TimeArr;
rec.IoUall      = IoUall;
rec.F1all       = F1all;
rec.lastWarn    = lastwarn;                       % 直近の警告（RadiiOfInfluence等）
rec.matlabVer   = version;
rec.runTime     = char(datetime('now','Format','yyyy-MM-dd HH:mm:ss'));

save(sprintf('rec_%s.mat', cfg.tag), 'rec');

fid = fopen(sprintf('rec_%s.json', cfg.tag), 'w', 'n', 'UTF-8');
fprintf(fid, '%s', jsonencode(rec, 'PrettyPrint', true));
fclose(fid);

fprintf('\n=== 記録を保存しました: rec_%s.{mat,json} ===\n', cfg.tag);
fprintf('  ROI          : [%d %d %d %d]\n', rec.extractPos);
fprintf('  対応点       : %d 点 (x %.0f-%.0f, y %.0f-%.0f)\n', rec.corrN, rec.corrSimHull);
fprintf('  bestTh       : %.4f\n', rec.bestTh);
fprintf('  maskOilN(t0) : %d   ← 条件間で一致すべき検算値\n', rec.maskOilN_t0);
fprintf('  IoU          : %s\n', mat2str(round(rec.IoUall,4)));
fprintf('  F1           : %s\n', mat2str(round(rec.F1all,4)));


%% Functions
% 画像抽出

function I = getFrameColor(vfile,t)
    vr = VideoReader(vfile);
    vr.CurrentTime = max(0,min(t,vr.Duration));
    I = readFrame(vr);
end

function I = getFrameGray(vfile,t)
    vr = VideoReader(vfile);
    vr.CurrentTime = max(0,min(t,vr.Duration));
    I = rgb2gray(readFrame(vr));
end



% 描画関数

function imcompare_sp121(imobs, imsim, title1, title2, gset)
f1 = figure;
f1.Position(1,3) = 1500;
subplot(1,2,1);
imshow(imobs);
title(title1{1},'FontName',gset.fontN,'FontSize',gset.fontS);
subplot(1,2,2);
imshow(imsim);
title(title2{1},'FontName',gset.fontN,'FontSize',gset.fontS);
end


% 画像切り抜き

function [I_sim_roi, I_obs_roi, pos] = imextract(I_sim_ori, I_obs_ori, gset, flag, extractArea)

I_sim = im2double(I_sim_ori);
I_obs = im2double(I_obs_ori);

switch flag.HardCode_ExtractArea
    case 0
    f = figure('Visible','on');   % 表示OFFモードでも選択UIは見えないと操作できない
    imshow(I_sim,[]);
    title('矩形をドラッグして選択 (ダブルクリックで確定)');
    
    % cpselect みたいにマウス操作で ROI を描いてもらう
    h = drawrectangle('Color','y','LineWidth',1.5);  % ユーザーがドラッグして調整
    
    wait(h);                                        % ユーザーがダブルクリックするまで待つ
    pos = round(h.Position);  % [x, y, width, height]
    close(f)
    case 1
    pos = extractArea;
end
% その領域だけを切り出し
I_sim_roi = imcrop(I_sim, pos);

I_obs_roi = imcrop(I_obs, pos);

imcompare_sp121(I_sim_roi, I_obs_roi, {'計算画像'}, {'計測画像'}, gset);
end


% 対応点設定

function corrPoint = SetAdjImgPoint(flag, im)

switch flag.HardCode_AdjImgPoint_t0
    case 0
% corrPoint.sim = [689.852517985611 557.982014388489;689.75 516.25;649.75 557.25;693.25 600.75;733.75 560.75;889.75 582.25;891.25 446.75;888.25 722.75;1028.25 582.25;1213.01798561151 626.615107913669;1220.78776978417 402.586330935252;1209.13309352518 842.874100719424;1439.63669064748 626.615107913669;685.967625899281 322.298561151079;619.924460431655 387.046762589928;559.061151079137 468.629496402878;573.305755395683 664.169064748201;652.298561151079 715.967625899281;745.535971223022 761.291366906475;858.197841726619 792.370503597122;960.5 842.874100719424;1396.90287769784 851.938848920863;1501.79496402878 656.39928057554;1481.07553956835 550.212230215827;1446.11151079137 445.320143884892;1378.77338129496 396.111510791367;1316.61510791367 352.08273381295;1209.13309352518 344.312949640288;1115.89568345324 306.758992805755;1042.08273381295 310.643884892086;968.269784172662 321.003597122302;904.81654676259 304.169064748201;789.564748201439 311.938848920863];
% corrPoint.obs = [345.392086330935 545.032374100719;344.75 468.75;266.75 543.75;346.25 619.25;418.75 546.75;718.75 540.75;716.25 295.25;717.25 781.25;968.75 540.25;1338.62949640288 534.672661870504;1316.61510791367 157.838129496403;1338.62949640288 890.787769784173;1664.96043165468 538.557553956834;354.456834532374 172.08273381295;248.269784172662 293.809352517986;183.521582733813 424.60071942446;265.104316546763 736.687050359712;397.190647482014 811.794964028777;568.125899280576 848.053956834532;741.651079136691 886.902877697842;919.061151079137 929.636690647482;1631.29136690647 849.348920863309;1759.4928057554 513.953237410072;1707.69424460432 366.327338129496;1619.63669064748 194.097122302158;1506.97482014388 124.169064748201;1390.42805755396 73.6654676258993;1210.42805755396 65.8956834532374;1052.44244604317 62.0107913669065;943.665467625899 78.8453237410072;824.528776978417 93.0899280575539;711.86690647482 102.154676258993;521.507194244604 120.28417266187];
corrPoint.sim = [692.442446043165 557.982014388489;891.86690647482 585.176258992806;1207.8381294964 624.025179856115;561.651079136691 475.104316546763;693.737410071942 322.298561151079;908.701438848921 306.758992805755;1053.73741007194 315.823741007194;1122.37050359712 308.053956834532;1316.61510791367 353.377697841727;1447.40647482014 441.435251798561;1501.79496402878 653.809352517986;1396.90287769784 854.528776978417;1267.40647482014 831.219424460432;1170.28417266187 911.507194244604;1022.65827338129 863.593525179856;963.089928057554 841.579136690647;745.535971223022 753.521582733813;577.190647482014 661.579136690647;555.176258992806 576.111510791367;617.334532374101 396.111510791367;632.874100719425 554.097122302158;754.60071942446 556.687050359712;691.147482014389 498.413669064748;691.147482014389 617.55035971223;899.636690647482 445.320143884892;894.456834532374 737.982014388489;793.44964028777 475.104316546763;781.794964028777 670.643884892086;995.464028776978 488.053956834532;1030.42805755396 583.881294964029;991.579136690647 686.18345323741;1213.01798561151 397.406474820144;1215.60791366906 854.528776978417;1434.45683453237 629.205035971223;1351.57913669065 453.089928057554;1376.18345323741 782.010791366906;1095.17625899281 813.089928057554;1096.47122302158 425.895683453237;966.974820143885 744.456834532374;868.557553956835 762.586330935252;1014.88848920863 805.320143884892;1077.04676258993 393.521582733813;1403.37769784173 576.111510791367];
corrPoint.obs = [342.802158273381 545.032374100719;718.341726618705 541.147482014389;1320.5 541.147482014389;197.76618705036 424.60071942446;296.18345323741 196.687050359712;705.392086330935 90.5;948.845323741007 77.5503597122303;1060.21223021583 73.6654676258993;1387.8381294964 78.8453237410072;1607.98201438849 200.571942446043;1756.90287769784 513.953237410072;1622.22661870504 840.28417266187;1447.40647482014 857.118705035971;1298.48561151079 987.910071942446;1038.19784172662 946.471223021583;930.715827338129 937.406474820144;564.241007194245 840.28417266187;280.643884892086 734.097122302158;191.291366906475 613.665467625899;234.025179856115 315.823741007194;202.946043165468 545.032374100719;450.284172661871 546.327338129496;338.91726618705 422.010791366906;346.687050359712 660.28417266187;722.226618705036 289.924460431655;728.701438848921 785.895683453237;537.046762589928 374.097122302158;564.241007194245 715.967625899281;875.032374100719 352.08273381295;969.564748201439 526.902877697842;933.305755395683 678.413669064748;1303.6654676259 161.723021582734;1312.73021582734 905.032374100719;1664.96043165468 556.687050359712;1534.1690647482 238.125899280576;1591.14748201439 815.679856115108;1093.88129496403 838.989208633094;1067.98201438849 223.881294964029;916.471223021583 792.370503597122;785.679856115108 841.579136690647;1003.23381294964 868.773381294964;1020.06834532374 190.212230215827;1617.04676258993 398.701438848921];

    case 1
[corrPoint.sim, corrPoint.obs] = cpselect(im.sim_t0, im.obs_t0, 'Wait', true);
end

% 型指定
corrPoint.sim = double(corrPoint.sim);
corrPoint.obs = double(corrPoint.obs);
end


% 歪み補正誤差確認

function warperrcheck(tform, corrPoint, gset)
[xb, yb] = transformPointsInverse(tform, corrPoint.sim(:,1), corrPoint.sim(:,2)); % Sim→試験の逆変換
obs_est   = [xb, yb];

err  = hypot(obs_est(:,1) - corrPoint.obs(:,1), obs_est(:,2) - corrPoint.obs(:,2));
rmse = sqrt(mean(err.^2)); % 二乗平均平方根誤差 
mx   = max(err);

fprintf("CP誤差: RMSE = %.3f px, Max = %.3f px, N = %d\n", rmse, mx, numel(err));

% 描画
figure;
plot(corrPoint.sim(:,1), corrPoint.sim(:,2),'bo', ...          % Simの元の点
     corrPoint.obs(:,1), corrPoint.obs(:,2),'ro', ...          % 試験の点
     obs_est(:,1), obs_est(:,2),'g+');     % 試験→LWM→Sim
legend('選択点 (Sim)','選択点 (Obs)','Sim→warp→Obs');
axis equal;
grid on;
xlabel('Coordinate-x [m]','fontname',gset.fontN,'fontsize',gset.fontS);
ylabel('Coordinate-y [m]','fontname',gset.fontN,'fontsize',gset.fontS);
set(gca,'fontname',gset.fontN,'fontsize',gset.fontS,'linewidth',gset.linwid);
title('局所重み付き平均変換の誤差チェック','fontname',gset.fontN,'fontsize',gset.fontS);
end


% 2画像オーバーレイ

function imgoveray(Ima, Imb, w)

[row, col, ~] = size(Ima);

hig = row/col * w;
clf;
f = figure;
% 前提: im.obs_t0, bg_sim_aligned が同サイズであること
assert(isequal(size(Ima), size(Imb)), "サイズが違う");

% Live Editor の Axes にオーバーレイを描く
imshow(Ima,[]);
axis equal;
hold on;
hTop = imshow(Imb,[]);
hold off;

for n = 0:0.1:1
hTop.AlphaData = n;
f.Position(1,3) = w;
f.Position(1,4) = hig;
pause(1.0)
end

f.Position(1,3) = w;
f.Position(1,4) = hig;
end


% ヒストグラム描画

function myhist(dat,gset,xlab,ylab,titl)
figure;
histogram(dat,0:0.01:1);
grid on;
xlim([0 1]);
xlabel(xlab{1},'fontname',gset.fontN,'fontsize',gset.fontS);
ylabel(ylab{1},'fontname',gset.fontN,'fontsize',gset.fontS);
set(gca,'fontname',gset.fontN,'fontsize',gset.fontS,'linewidth',gset.linwid);
title(titl{1},'fontname',gset.fontN,'fontsize',gset.fontS);
end


% 赤色分布把握

function aNred = redhistcheck(Iin, gset)
% 型変換
I = im2double(Iin);   % 実験画像（RGB, 0-1）
% 色空間変換
lab = rgb2lab(I);
a   = lab(:,:,2);     % a* > 0 が赤方向
aNred  = mat2gray(a); % 0〜1 に正規化（相対的な赤さ）
% ヒストグラム確認
myhist(aNred,gset,{'相対的な赤さ'},{'頻度'},{'画像内の赤色頻度'});
end


% 赤色領域取得

function maskRed = getredarea(I, aN, t_base)
% t_base = graythresh(aN);       % Otsu で自動しきい値

maskRed = aN > t_base;

% 結果確認
overlay = imoverlay(I, bwperim(maskRed), [1 1 0]);
figure;
imshow(overlay);
end


% グレー分布把握

function S = grayhistcheck(Iin, gset)
% 色空間変換
Ihsv = rgb2hsv(Iin);
S    = Ihsv(:,:,2);
aNgray  = mat2gray(S);             % 0〜1 に正規化（相対的な赤さ）

% ヒストグラム確認
myhist(aNgray,gset,{'相対的な赤さ'},{'頻度'},{'画像内のグレー頻度'});
end


% グレー領域除去

function maskStrong_graycut = removegrayarea(maskRed, S, Iin, th_sat)
maskStrong_graycut = maskRed & (S > th_sat);

overlay = imoverlay(Iin, bwperim(maskStrong_graycut), [1 1 0]);
figure;
imshow(overlay);

end


% オイル領域抽出(計算画像)

function [dens_sim] = extractSimOilArea(Imin, th_color, densMax)
% 0) 正規化
I_rgb = im2double(Imin);   % [0,1] に揃える

% 1) カラーマップ定義（青→赤，0〜densMax）
N = 256;                       % カラーマップの分解能
cmap = jet(N);                 % 必要に応じて parula / turbo 等に変更可

% 2) 画像とカラーマップを Lab 空間に変換
I_lab = rgb2lab(I_rgb);        % H×W×3
[H, W, ~] = size(I_lab);
pix_lab = reshape(I_lab, [H*W, 3]);   % Npix×3

cmap_lab = rgb2lab(reshape(cmap, [N, 1, 3]));
cmap_lab = reshape(cmap_lab, [N, 3]); % N×3

% 3) 各画素がカラーマップ上のどの色に一番近いかを求める
Npix    = H * W;
dist_min = inf(Npix, 1);
idx_min  = zeros(Npix, 1, 'uint16');   % 最近傍カラーマップインデックス

for j = 1:N
    c = cmap_lab(j, :);                % 1×3
    d2 = sum((pix_lab - c).^2, 2);     % Npix×1, Lab距離^2
    mask = d2 < dist_min;
    dist_min(mask) = d2(mask);
    idx_min(mask)  = j;
end

% 4) インデックス → 粒子数密度 [0,densMax] に線形マッピング
val = (double(idx_min) - 1) / (N - 1) * densMax;
dens_sim = reshape(val, [H, W]);             % 粒子数密度マップ

% 5) 色差しきい値で「オイルらしい画素」だけ残す
dist_min = sqrt(dist_min);                   % Lab距離に戻す
oilMask_sim = reshape(dist_min < th_color, [H, W]);  % true=オイル

% オイル以外は NaN にする
dens_sim(~oilMask_sim) = NaN;

figure;
imagesc(dens_sim, [0 densMax]);
axis image off;
colormap(jet); colorbar;
end



function [IoU_best, F1_best, bestTh] = BVSweep(maskOil1, dens_sim, gset, figsiz, flag, bestThin) %#ok<INUSD>
%% === オイル閾値を IoU / F1 最大化で決める ===
% 前提:
%   dens_sim : CAE 粒子数密度 [H x W double] （CAE 無いところは NaN）
%   maskOil1 : 実験オイルマスク [H x W logical or double]

%% 0) パラメータ
metricToUse = 'IoU';   % 'IoU' か 'F1'
nTh = 400;             % 閾値の分割数

%% 1) 入力整理
if ~exist('dens_sim','var') || ~exist('maskOil1','var')
    error('dens_sim と maskOil1 をワークスペースに用意してから実行して．');
end

gtMask = maskOil1 ~= 0;                 % 実験側 GT マスク（logical）
[H, W] = size(gtMask);

% CAE 計算がある画素だけ取り出し
idxSim    = ~isnan(dens_sim);
densValid = dens_sim(idxSim);
densValid = densValid(:);

if isempty(densValid)
    error('dens_sim に有効な値がありません（全部 NaN）．');
end

dmin = min(densValid);
dmax = max(densValid);

% 閾値リスト
thList   = linspace(dmin, dmax, nTh);
IoU_list = nan(size(thList));
F1_list  = nan(size(thList));

%% 2) 閾値を sweep して IoU / F1 計算
for k = 1:numel(thList)
    th = thList(k);

    % --- CAE 側オイルマスク（dens_sim >= th）---
    predMask = false(H, W);                 % 全画素 0 で初期化
    predMask(idxSim) = dens_sim(idxSim) >= th;  % CAE 定義域だけ閾値判定
    % dens_sim が NaN のところは自動的に pred=0（＝「オイル無し」と扱う）

    % --- 混同行列 ---
    tp = nnz( predMask &  gtMask);
    fn = nnz(~predMask &  gtMask);
    fp = nnz( predMask & ~gtMask);
    % tn は IoU/F1 では使わないので省略

    denomIoU = tp + fp + fn;
    if denomIoU > 0
        IoU_list(k) = tp / denomIoU;
    end

    denomF1 = 2*tp + fp + fn;
    if denomF1 > 0
        F1_list(k) = 2*tp / denomF1;
    end
end

%% 3) IoU / F1 最大の閾値を選ぶ
[bestIoU, idxIoU] = max(IoU_list);
[bestF1,  idxF1 ] = max(F1_list);

switch flag
    case 0
switch metricToUse
    case 'IoU'
        bestTh = thList(idxIoU);
    case 'F1'
        bestTh = thList(idxF1);
    otherwise
        error('metricToUse は ''IoU'' か ''F1'' にして．');
end
    case 1
        bestTh = bestThin;
end

%% 4) ベスト閾値で最終マスクとスコア再計算
bestPredMask = false(H, W);
bestPredMask(idxSim) = dens_sim(idxSim) >= bestTh;

tp = nnz( bestPredMask &  gtMask);

fn = nnz(~bestPredMask &  gtMask);

fp = nnz( bestPredMask & ~gtMask);

% figure;
% imshow(gtMask)
% title('試験画像オイルマスク','fontname',gset.fontN,'fontsize',gset.fontS);

f = figure;
f.Position(1,3) = figsiz(1);
f.Position(1,4) = figsiz(2);

subplot(2,3,1)
imshow(gtMask)
title('Obs');
subplot(2,3,2)
imshow(dens_sim)
title('Sim');
subplot(2,3,3)
imshow(bestPredMask)
title('IoUが最大化する閾値の設定結果');
subplot(2,3,4)
imshow(bestPredMask &  gtMask)
title('TP')
subplot(2,3,5)
imshow(~bestPredMask &  gtMask)
title('FN')
subplot(2,3,6)
imshow( bestPredMask & ~gtMask)
title('FP')

IoU_best = tp / max(tp + fp + fn, 1);
F1_best  = 2*tp / max(2*tp + fp + fn, 1);

fprintf('=== 閾値探索結果 ===\n');
fprintf('  metricToUse : %s\n', metricToUse);
fprintf('  bestTh      : %.6g\n', bestTh);
fprintf('  IoU_best    : %.4f\n', IoU_best);
fprintf('  F1_best     : %.4f\n', F1_best);

%% 5) 可視化
figure;

subplot(1,2,1);
plot(thList, IoU_list, 'LineWidth', 1.2);
hold on;
plot(bestTh, bestIoU, 'ro', 'MarkerSize', 8, 'LineWidth', 1.5);
grid on;
xlabel('threshold'); ylabel('IoU');
title(sprintf('IoU vs th (max=%.4f)', bestIoU));

subplot(1,2,2);
plot(thList, F1_list, 'LineWidth', 1.2);
hold on;
plot(bestTh, bestF1, 'ro', 'MarkerSize', 8, 'LineWidth', 1.5);
grid on;
xlabel('threshold'); ylabel('F1');
title(sprintf('F1 vs th (max=%.4f)', bestF1));
end


% 付録
% [IoU]
% Jaccard, P., 1901. Étude comparative de la distribution florale dans une portion des Alpes et du Jura. Bull. Soc. Vaudoise Sci. Nat., 37, 547–579．
% （Jaccard index として後に広く知られる集合類似度指標．コンピュータビジョン分野では Intersection over Union（IoU）として用いられる．）
% [F1]
% F-measure の起源（情報検索）
% C. J. van Rijsbergen, Information Retrieval, Butterworths, 1979．→ Fβ measure の定義と動機付け（Precision と Recall を一つの効率指標にまとめる）．
% F1スコアの一般的な定義と性質
% “F-score” の総説的説明（Wikipedia だが定義・性質の整理としては十分使える）
% Peter Christen, “A Review of the F-Measure: Its History, Properties, Criticism, and Alternatives”, 2023．
% Dice係数（＝F1）の元論文＆画像セグメンテーションでの標準評価
% L. R. Dice, “Measures of the amount of ecologic association between species”, Ecology, 1945．
% T. Sørensen, 1948 の類似指標論文．
% A. A. Taha, A. Hanbury, “Metrics for evaluating 3D medical image segmentation: analysis, selection, and tool”, BMC Medical Imaging, 2015．→ 医用3Dセグメンテーションにおける Dice／Jaccard を含む 20指標の整理．
% Dice＝F1 であることを明示している資料（説明用）
% 多くの解説が「Dice係数は F1スコアと等価」と明示している（例：MISの評価解説記事など）．