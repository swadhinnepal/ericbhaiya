#!/usr/bin/env python3
"""Linux check only: dump GenSpotCO.mlmodel (a CoreML TreeEnsembleRegressor) into a JSON file the
CoreML shim can evaluate. usage: mlmodel_to_json.py GenSpotCO.mlmodel OUT.json  (needs coremltools)"""
import json, sys
import coremltools as ct
s = ct.utils.load_spec(sys.argv[1])
assert s.WhichOneof('Type') == 'treeEnsembleRegressor', s.WhichOneof('Type')
t = s.treeEnsembleRegressor; e = t.treeEnsemble
assert t.postEvaluationTransform == 0 and e.numPredictionDimensions == 1
trees = {}
for n in e.nodes:
    trees.setdefault(n.treeId, {})[n.nodeId] = n
LEAF = 6  # LeafNode
modes = {0: 'LE', 1: 'LT', 2: 'GE', 3: 'GT', 4: 'EQ', 5: 'NE'}   # TreeEnsembleParameters.TreeNode.TreeNodeBehavior
out_trees = []
for tid in sorted(trees):
    nodes = trees[tid]; ids = sorted(nodes); idx = {nid: i for i, nid in enumerate(ids)}
    T = {'f': [], 'x': [], 'l': [], 'r': [], 'v': [], 'm': [], 'mt': []}
    for nid in ids:
        n = nodes[nid]
        if n.nodeBehavior == LEAF:
            T['f'].append(-1); T['x'].append(0); T['l'].append(-1); T['r'].append(-1); T['m'].append('')
            T['v'].append(sum(ev.evaluationValue for ev in n.evaluationInfo)); T['mt'].append(False)
        else:
            T['f'].append(n.branchFeatureIndex); T['x'].append(n.branchFeatureValue)
            T['l'].append(idx[n.trueChildNodeId]); T['r'].append(idx[n.falseChildNodeId])
            T['m'].append(modes[n.nodeBehavior]); T['v'].append(0); T['mt'].append(n.missingValueTracksTrueChild)
    out_trees.append(T)
md = s.description.metadata
json.dump({'inputs': [i.name for i in s.description.input], 'outputs': [o.name for o in s.description.output],
           'base': list(e.basePredictionValue), 'author': md.author, 'shortDescription': md.shortDescription,
           'versionString': md.versionString, 'license': md.license,
           'userDefined': dict(md.userDefined), 'trees': out_trees}, open(sys.argv[2], 'w'))
print(f'mlmodel_to_json: {len(out_trees)} trees, {len(e.nodes)} nodes, {len(s.description.input)} inputs')
