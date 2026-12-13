
import torch
import torch.nn as nn
import math
from models.quant_layer import *



cfg = {
    'VGG11': [64, 'M', 128, 'M', 256, 256, 'M', 512, 512, 'M', 512, 512, 'M'],
    'VGG13': [64, 64, 'M', 128, 128, 'M', 256, 256, 'M', 512, 512, 'M', 512, 512, 'M'],
    'VGG16_quant': [64, 64, 'M', 128, 128, 'M', 256, 256, 256, 'M', 512, 512, 512, 'M', 512, 512, 512, 'M'],
    'VGG16': ['F', 64, 'M', 128, 128, 'M', 256, 256, 256, 'M', 512, 512, 512, 'M', 512, 512, 512, 'M'],
    'VGG19': [64, 64, 'M', 128, 128, 'M', 256, 256, 256, 256, 'M', 512, 512, 512, 512, 'M', 512, 512, 512, 512, 'M'],
}


class VGG_quant(nn.Module):
    def __init__(self, vgg_name):
        super(VGG_quant, self).__init__()
        self.features = self._make_layers(cfg[vgg_name])
        self.classifier = nn.Linear(512, 10)

    def forward(self, x):
        out = self.features(x)
        out = out.view(out.size(0), -1)
        out = self.classifier(out)
        return out

    def _make_layers(self, cfg):
        layers = []
        in_channels = 3
        for x in cfg:
            if x == 'M':
                layers += [nn.MaxPool2d(kernel_size=2, stride=2)]
            elif x == 'F':  # This is for the 1st layer
                layers += [nn.Conv2d(in_channels, 64, kernel_size=3, padding=1, bias=False),
                           nn.BatchNorm2d(64),
                           nn.ReLU(inplace=True)]
                in_channels = 64
            else:
                layers += [QuantConv2d(in_channels, x, kernel_size=3, padding=1),
                           nn.BatchNorm2d(x),
                           nn.ReLU(inplace=True)]
                in_channels = x
        layers += [nn.AvgPool2d(kernel_size=1, stride=1)]
        return nn.Sequential(*layers)

    def show_params(self):
        for m in self.modules():
            if isinstance(m, QuantConv2d):
                m.show_params()
    

def VGG16_quant(**kwargs):
    model = VGG_quant(vgg_name = 'VGG16_quant', **kwargs)
    return model


# Project: VGG16 with one squeezed 8x8 conv layer (no BN after it), mapped on the 8x8 systolic array.
# Indices in model.features:
#   features[24] QuantConv2d(256 -> 8)   + BN + ReLU
#   features[27] QuantConv2d(8 -> 8)     + ReLU        <- squeezed layer, no BatchNorm
#   features[29] QuantConv2d(8 -> 512)   + BN + ReLU   <- its prehooked input is checked against psum_recovered
class VGG_quant_squeeze(VGG_quant):
    def __init__(self, squeeze_ch=8):
        self.squeeze_ch = squeeze_ch
        super(VGG_quant_squeeze, self).__init__('VGG16_quant')

    def _make_layers(self, cfg):
        c = self.squeeze_ch
        conv_cfg = [64, 64, 'M', 128, 128, 'M', 256, 256, 256, 'M', c, 'S', 512, 'M', 512, 512, 512, 'M']
        layers = []
        in_channels = 3
        for x in conv_cfg:
            if x == 'M':
                layers += [nn.MaxPool2d(kernel_size=2, stride=2)]
            elif x == 'S':  # squeezed c -> c conv, conv -> relu (BN removed)
                layers += [QuantConv2d(c, c, kernel_size=3, padding=1),
                           nn.ReLU(inplace=True)]
                in_channels = c
            else:
                layers += [QuantConv2d(in_channels, x, kernel_size=3, padding=1),
                           nn.BatchNorm2d(x),
                           nn.ReLU(inplace=True)]
                in_channels = x
        layers += [nn.AvgPool2d(kernel_size=1, stride=1)]
        return nn.Sequential(*layers)


def VGG16_quant_squeeze(**kwargs):
    return VGG_quant_squeeze(**kwargs)



