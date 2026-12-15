"""M817k: v3 surface bounds preserve real planar geometry, not fake thickness."""
import importlib.util
from pathlib import Path
from types import SimpleNamespace as NS
import unittest

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('placement', ROOT/'system/asset-manager/real_estate_part_placement.py')
placement = importlib.util.module_from_spec(spec)
spec.loader.exec_module(placement)


class Matrix:
    def __init__(self, shift=(0,0,0)):
        self.shift = shift
    def inverted_safe(self):
        return Matrix(tuple(-v for v in self.shift))
    def __matmul__(self, value):
        if isinstance(value, Matrix):
            return Matrix(tuple(a+b for a,b in zip(self.shift,value.shift)))
        return tuple(a+b for a,b in zip(self.shift,value))


def mesh(name, points, faces, shift=(0,0,0)):
    return NS(name=name, matrix_world=Matrix(shift), data=NS(
        vertices=[NS(co=point) for point in points],
        polygons=[NS(vertices=face) for face in faces]))


class PlanarBounds(unittest.TestCase):
    def inspect(self, part):
        return placement.inspect_origin_placements(NS(matrix_world=Matrix((10,20,30))), [part])[part.name]

    def test_flat_mesh_all_axes_with_offset_and_loose_vertex(self):
        for axis in range(3):
            with self.subTest(axis=axis):
                points = [(0,0,0), (2,0,0), (2,4,0), (0,4,0)]
                # Choose a different normal axis without changing face area.
                points = [p[axis+1:]+p[:axis+1] for p in points]
                part = mesh('glass', points+[(900,900,900)], [(0,1,2,3)], (12,23,34))
                result = self.inspect(part)
                center = [2+(min(p[0] for p in points)+max(p[0] for p in points))/2,
                          3+(min(p[1] for p in points)+max(p[1] for p in points))/2,
                          4+(min(p[2] for p in points)+max(p[2] for p in points))/2]
                self.assertEqual(result['centerInPivot'], [-center[0],center[2],center[1]])
                self.assertEqual(result['version'], 3)
                self.assertEqual(result['size'].count(0), 1)
                self.assertEqual(sorted(result['size']), [0,2,4])

    def test_thin_surface_unchanged(self):
        part = mesh('thin', [(0,0,0),(2,0,0),(2,4,0.000002)], [(0,1,2)], (10,20,30))
        self.assertEqual(self.inspect(part)['size'], [2,0.000002,4])

    def test_bad_geometry_names_mesh_and_does_not_pass(self):
        for points,faces,message in [
            ([(0,0,0),(1,0,0),(2,0,0)], [(0,1,2)], 'bounding box.*size XYZ'),
            ([(0,0,0),(1,1,1),(2,2,2)], [(0,1,2)], 'non-degenerate'),
            ([(0,0,0),(1,0,0),(0,1,0)], [], 'no surface faces'),
            ([(0,0,0),(1,0,0),(0,float('nan'),0)], [(0,1,2)], 'invalid coordinates'),
            ([(0,0,0),(1,0,0),(5,5,0),(6,5,0)], [(0,1,1),(2,3,3)], 'non-degenerate'),
        ]:
            with self.subTest(message=message):
                with self.assertRaisesRegex(ValueError, 'broken: .*'+message):
                    self.inspect(mesh('broken',points,faces))

    def test_v2_still_rejects_planar_geometry(self):
        with self.assertRaisesRegex(ValueError, 'unusable'):
            placement.placement([(0,0,0),(2,3,4)], [(0,0,0),(2,3,0)])

    def test_studio_accepts_planar_metadata_but_requires_positive_import_size(self):
        text = (ROOT/'system/studio-plugin/modules/StudioRealEstatePartPlacement.luau').read_text()
        origin = text.split('function Placement.AlignOrigin(',1)[1].split('function Placement.Align(',1)[0]
        self.assertIn('nonzeroAxes < 2', origin)
        self.assertIn('declaredSize.X < 0', origin)
        self.assertIn('actual <= 0', origin)
        self.assertIn('mesh.PivotOffset = originalFrame:ToObjectSpace(housePivot)', origin)
        self.assertNotIn('mesh.CFrame =', origin)
        self.assertIn('size.X <= 0 or size.Y <= 0 or size.Z <= 0',text.split('function Placement.AlignOrigin(',1)[0])
