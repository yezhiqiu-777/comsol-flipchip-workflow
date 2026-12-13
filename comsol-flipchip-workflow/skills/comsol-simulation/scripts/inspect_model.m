function out = inspect_model(model)
% Read only. Pass an already connected LiveLink model. No loading, solving or saving.
out = struct('matlab',version,'components',struct(),'parameters',struct(), 'errors',{{}});
out.studies = readTags(@() model.study.tags(),'study');
out.solvers = readTags(@() model.sol.tags(),'sol');
out.globalSelections = readTags(@() model.selection.tags(),'selection');
cs = readTags(@() model.component.tags(),'component');
for i=1:numel(cs)
    c = model.component(cs{i});
    item = struct();
    item.geometry = readTags(@() c.geom.tags(),'geom');
    item.selection = readTags(@() c.selection.tags(),'selection');
    item.material = readTags(@() c.material.tags(),'material');
    item.physics = readTags(@() c.physics.tags(),'physics');
    item.multiphysics = readTags(@() c.multiphysics.tags(),'multiphysics');
    item.mesh = readTags(@() c.mesh.tags(),'mesh');
    out.components.(matlab.lang.makeValidName(cs{i})) = item;
end
names = readTags(@() model.param.varnames(),'param');
for i=1:numel(names)
    try
        out.parameters.(matlab.lang.makeValidName(names{i})) = char(model.param.get(names{i}));
    catch err
        out.errors{end+1} = [names{i} ' ' err.message];
    end
end
if nargout==0, disp(jsonencode(out)); end
    function a = readTags(getter,label)
        try
            raw = getter(); a = cell(1,numel(raw));
            for j=1:numel(raw), a{j} = char(raw(j)); end
        catch err
            a = {}; out.errors{end+1} = [label ' ' err.message];
        end
    end
end
