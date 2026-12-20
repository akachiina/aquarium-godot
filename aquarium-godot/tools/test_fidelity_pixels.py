import unittest
from PIL import Image
from fidelity_pixels import witness


class CropWitness(unittest.TestCase):
    def setUp(self):
        self.on = Image.new("RGB", (16,16))
        self.on.putdata([(40+(i%8)*25,90,160) for i in range(256)])
        self.off = Image.new("RGB", self.on.size, (10,0,0))

    def test_identifies_named_art_not_background_activity(self):
        self.assertEqual(witness(self.on,self.off,self.on.copy())[0], "pixel_match")
        self.assertEqual(witness(self.on,self.off,self.off.copy())[0], "pixel_negative_control_match")
        self.assertEqual(witness(self.on,self.off,Image.new("RGB",self.on.size,"yellow"))[0],
                         "pixel_unverified")

    def test_refuses_flat_unseparated_or_misaligned_references(self):
        self.assertEqual(witness(self.on,self.on,self.on)[0], "pixel_unverified")
        flat = Image.new("RGB",self.on.size,"red")
        self.assertEqual(witness(flat,self.off,flat)[0], "pixel_unverified")
        with self.assertRaises(ValueError):
            witness(self.on,self.off,self.on.resize((32,32)))
