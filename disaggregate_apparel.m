clc
clear

% Disaggregate the apparel sector of a 65-sector MRIO for one period.
% Put the input files in the current folder and run this script first.
load('gtap.mat','Z','X','Y','VA')
load('production_factor.mat','production_factor')
load('FACTORSS3.mat','FACTORSS3')
load('va_factor.mat','va_factor')
load('prices.mat','prices','meanFastPrice')

% Columns follow Traditional Apparel, Other Fast Fashion, H&M Group,
% Inditex, Gap Inc. and Fast Retailing. Only fast-fashion VA rates are used.
nReg = numel(X) / 65;
if size(production_factor,1) ~= nReg, production_factor = production_factor.'; end
if size(FACTORSS3,1) ~= nReg, FACTORSS3 = FACTORSS3.'; end
assert(ismember(numel(va_factor),[5 6]) && numel(prices) == 6);
[X,x3,f3,va4] = splitApparel(Z,X,Y,VA,production_factor,FACTORSS3, ...
    va_factor(end-4:end),prices,meanFastPrice);

% X is now the balanced transaction matrix and x3 is total output.
save('apparel_mrio.mat','X','x3','f3','va4','-v7.3')

function [Znew, xNew, Ynew, vaNew] = splitApparel(Z, x, Y, VA, ...
    production, sales, vaRates, prices, meanFastPrice)
% Split apparel (sector 28) into six sectors in every region.
% Production and sales shares are region by group. Group order is
% Traditional Apparel, Other Fast Fashion, H&M Group, Inditex, Gap Inc.,
% Fast Retailing. Supply six prices and five fast-fashion value-added rates.
% VA contains value-added components by account. Y groups columns by region.

x = x(:);
regions = size(production,1);
assert(size(production,2) == 6 && isequal(size(production),size(sales)));
sectors = numel(x) / regions;
old = 28:sectors:numel(x);
oldOutput = x(old);
empty = sum(production,2) == 0 & oldOutput == 0;
production(empty,1) = 1;
assert(all(production >= 0,'all') && all(abs(sum(production,2)-1) < 1e-8));
sales = max(sales,0);
sales(sum(sales,2) == 0,1) = 1;
sales = sales ./ sum(sales,2);

groups = (28:33).' + (0:regions-1) * (sectors+5);
apparel = groups(:);
indices = (1:numel(x)).';
parent = repelem(indices,1 + 5*ismember(indices,old));
parent = parent(:);
shares = ones(size(parent));
shares(apparel) = reshape(production.',[],1);
xNew = x(parent) .* shares;

% Split supplying rows by output share. Apparel columns inherit the
% original input coefficients, with price adjustment on domestic apparel.
seed = Z(parent,parent) .* shares;
coeff = Z(:,old) ./ reshape(x(old),1,[]);
coeff(:,x(old) == 0) = 0;
fast = 1 ./ prices(2:6);
traditional = meanFastPrice / (prices(1) + meanFastPrice);
weights = [traditional; (1-traditional) * fast(:) / sum(fast)];
for r = 1:regions
    idx = groups(:,r);
    seed(:,idx) = coeff(parent,r) .* xNew(idx).';
    adjustment = weights * sum(production(r,:)) / (production(r,:) * weights);
    seed(idx,idx) = seed(idx,idx) .* adjustment.';
end

% Fast-fashion value added follows group rates. The residual belongs to
% traditional apparel, preserving the original regional total.
va = sum(VA,1);
vaNew = reshape(va(parent),1,[]);
for r = 1:regions
    idx = groups(:,r);
    fastVA = xNew(idx(2:6)).' .* vaRates(:).';
    vaNew(idx) = [va(old(r)) - sum(fastVA), fastVA];
end

% Balance origin totals against destination sales for each demand category.
Ynew = Y(parent,:);
categories = size(Y,2) / regions;
for j = 1:size(Y,2)
    destination = ceil(j / categories);
    allocation = splitDemand(Y(old,j),production,sales(destination,:));
    Ynew(apparel,j) = reshape(allocation.',[],1);
end
for r = 1:regions
    idx = groups(:,r);
    Ynew(idx,:) = limitDemand(Ynew(idx,:),xNew(idx),production(r,:).');
end

rowTarget = xNew - sum(Ynew,2);
colTarget = xNew - vaNew(:);
Znew = balanceGRAS(seed,rowTarget,colTarget);
end

function M = splitDemand(demand,production,sales)
% RAS with structural zeros. Preserve origin totals if sales are infeasible.
tol = 1e-12;
M = zeros(size(production));
active = demand > tol;
if sum(demand) <= tol || ~any(active)
    return
end
P = production(active,:);
rows = demand(active);
available = any(P > tol,1);
target = sum(demand) * sales;
first = find(available,1);
target(first) = target(first) + sum(target(~available));
target(~available) = 0;
block = P .* rows;
block(:,target <= tol) = 0;
for k = find(target > tol & sum(block,1) <= tol)
    allowed = P(:,k) > tol;
    block(allowed,k) = rows(allowed);
end
for iteration = 1:10000
    block = fitRows(block,rows,P,sales);
    totals = sum(block,1);
    for k = 1:6
        if target(k) <= tol
            block(:,k) = 0;
        elseif totals(k) > tol
            block(:,k) = block(:,k) * (target(k) / totals(k));
        else
            allowed = P(:,k) > tol;
            block(allowed,k) = target(k) / nnz(allowed);
        end
    end
    if max(abs(sum(block,2) - rows)) < 1e-10 && max(abs(sum(block,1) - target)) < 1e-10
        break
    end
end
if max(abs(sum(block,2) - rows)) >= 1e-10
    warning('Sales targets not reached. Preserving origin totals.');
    block = fitRows(block,rows,P,sales);
end
block(abs(block) < tol) = 0;
M(active,:) = fitRows(block,rows,P,sales);
end

function block = fitRows(block,rows,P,sales)
totals = sum(block,2);
valid = totals > 1e-12;
block(valid,:) = block(valid,:) .* (rows(valid) ./ totals(valid));
for i = find(~valid).'
    allowed = P(i,:) > 1e-12;
    w = sales .* allowed;
    if sum(w) <= 1e-12
        w = double(allowed);
    end
    block(i,:) = rows(i) * w / sum(w);
end
end

function Y = limitDemand(Y,output,shares)
% Transfer excess within the same origin, preserving each destination total.
for i = 1:6
    room = output - sum(Y,2);
    [excess,donor] = max(-room);
    if excess <= 1e-9
        return
    end
    room(room <= 1e-9 | shares <= 1e-9) = 0;
    assert(sum(room) >= excess - 1e-9,'Insufficient apparel output.');
    transfer = Y(donor,:) * (excess / sum(Y(donor,:)));
    Y(donor,:) = Y(donor,:) - transfer;
    Y = Y + (room / sum(room)) * transfer;
end
end

function Z = balanceGRAS(seed,rows,cols)
% Generalized RAS scales positive and negative flows reciprocally.
P = max(seed,0);
N = max(-seed,0);
r = ones(size(rows));
s = ones(size(cols));
for iteration = 1:10000
    previous = s;
    s = multiplier(cols,P.' * r,N.' * (1 ./ r));
    r = multiplier(rows,P * s,N * (1 ./ s));
    if iteration > 1 && max(abs(s - previous)) <= 1e-6
        Z = (r .* P) .* s.' - (N ./ r) ./ s.';
        return
    end
end
error('GRAS did not converge.');
end

function scale = multiplier(target,p,n)
scale = (target + sqrt(target.^2 + 4*p.*n)) ./ (2*p);
scale(p == 0) = -n(p == 0) ./ target(p == 0);
scale(~isfinite(scale) | scale == 0) = 1;
end
